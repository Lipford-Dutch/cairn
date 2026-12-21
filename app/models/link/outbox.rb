# Writes Link v1 events to the outbox (SPEC §8.1, §11.4, §12.4) in the
# transaction of the change they report, one row per connection whose peer
# has a record linked to the project and whose profile has the event, with
# that peer's records as the event's links: for a chat (cairn <-> techat), the
# rooms linked to the project, never a message a card came from. After the
# transaction commits, an active connection whose peer takes pushes is sent
# each one (Link::DeliverEventJob); every connection can also pull them.
# Every event is checked against the profile's schema before it is written:
# only plain text, no notes, bodies, answers, emails or money.
module Link::Outbox
  module_function

  # Emits type about project to every connection linked to it whose profile
  # has the event, with data as the profile names it.
  def emit(project, type, subject:, data:, actor: nil, cause: nil, only: nil)
    linked = Link::ExternalLink.accepted.for_project_level.where(project: project)
    connections = Link::Connection.not_revoked.where(id: linked.select(:link_connection_id))
    connections = connections.where(id: only.id) if only
    connections.find_each do |connection|
      next unless Link::Profile.emits?(connection.peer_app, type)

      links = connection.external_links.accepted.for_project_level.where(project: project, remote_app: connection.peer_app)
      types = Link::Profile.activity_link_types(connection.peer_app)
      links = links.where(remote_type: types) if types
      links = links.order(:id).map(&:record_ref)
      next if links.empty?

      write(connection, type, subject: subject, data: data, actor: actor, cause: cause, links: links)
    end
  end

  def write(connection, type, subject:, data:, actor:, cause:, links:)
    origin = connection.local_origin
    envelope = {
      protocol: Link::PROTOCOL, id: "evt_" + SecureRandom.alphanumeric(26), type: type,
      occurred_at: Time.current.utc.iso8601, source: { app: Link::APP, instance_id: Link::Identity.instance_id },
      subject: subject.call(origin), actor: actor_of(actor), links: links.first(50), cause: cause, data: data.call(origin)
    }.deep_stringify_keys
    schema = Link::Profile.events_schema(connection.peer_app)
    problems = Link::Schema.errors(schema, envelope)
    return Rails.logger.warn("Link: not sending #{type}: #{problems.to_sentence}") if problems.any?

    event = connection.events.create!(event_id: envelope["id"], event_type: type, body: envelope.to_json,
      occurred_at: Time.current, delivery_state: connection.push_target? ? "pending" : "skipped")
    ActiveRecord.after_all_transactions_commit { Link::DeliverEventJob.perform_later(event) } if connection.pushes?
    event
  end

  # A display name only, never an email (SPEC §8.1).
  def actor_of(member)
    return if member.nil?

    name = member.name.to_s.delete("@").gsub(/[\u0000-\u001f\u007f]/, " ").squish.truncate(100)
    { kind: member.agent? ? "agent" : "person", name: name } if name.present?
  end

  def url_for(record, origin)
    case record
    when Project then "#{origin}/projects/#{record.id}"
    when Card then "#{origin}/projects/#{record.project.id}/cards/#{record.id}"
    when TodoList then "#{origin}/projects/#{record.project_id}/todo_lists/#{record.id}"
    when Todo then "#{origin}/projects/#{record.project.id}/todos/#{record.id}"
    when CheckIn then "#{origin}/projects/#{record.project_id}/check_ins/#{record.id}"
    end
  end

  def ref(record, type, title, origin)
    { app: Link::APP, instance_id: Link::Identity.instance_id, type: type, id: record.id.to_s,
      url: url_for(record, origin), title: Link::ExternalLink.plain(title) }.compact
  end

  def project_data(project, origin)
    { id: project.id.to_s, name: Link::ExternalLink.plain(project.name).to_s, url: url_for(project, origin) }
  end

  # To-dos done and in all, across the project's lists (none in the trash).
  def project_progress(project)
    todos = Todo.where(trashed_at: nil).where(todo_list_id: TodoList.where(project: project).select(:id))
    [ todos.where.not(completed_at: nil).count, todos.count ]
  end

  # --- The rapport <-> cairn profile's events (SPEC §11.4) ---

  def project_created(project, template:, by: nil, cause: nil, only: nil)
    emit(project, "project.created", actor: by, cause: cause, only: only,
      subject: ->(origin) { ref(project, "project", project.name, origin) },
      data: ->(origin) { { project: project_data(project, origin),
        template: template && { id: template.id.to_s, name: Link::ExternalLink.plain(template.name).to_s } } })
  end

  def project_archived(project, by:)
    project_state(project, project.archived? ? "project.archived" : "project.restored", by)
  end

  def project_state(project, type, by)
    emit(project, type, actor: by, subject: ->(origin) { ref(project, "project", project.name, origin) },
      data: ->(origin) { { project: project_data(project, origin) } })
  end

  # The last open to-do on a list was completed.
  def todo_list_completed(list, by:)
    project = list.project
    done, total = project_progress(project)
    emit(project, "todo_list.completed", actor: by,
      subject: ->(origin) { ref(list, "todo_list", list.name, origin) },
      data: ->(origin) { { project: project_data(project, origin),
        todo_list: { id: list.id.to_s, name: Link::ExternalLink.plain(list.name).to_s, url: url_for(list, origin) },
        progress: { done: [ done, total ].min, total: total } } })
  end

  # A point on the hill crossed 50 going downhill, or reached 100.
  def hill_moved(point, from:, by:)
    to = point.position
    milestone = if to == 100 && from != 100 then "done"
    elsif !from.nil? && from < 50 && to.between?(50, 99) then "over_the_hill"
    end
    return unless milestone

    project = point.project
    emit(project, "hill_chart.milestone", actor: by,
      subject: ->(origin) { ref(project, "project", project.name, origin) },
      data: ->(origin) { { project: project_data(project, origin), milestone: milestone, position: to } })
  end

  # --- The cairn <-> techat profile's events (SPEC §12.4) ---

  # A card moved to another column (from and to are the columns' names).
  def card_moved(card, from:, to:, by:)
    project = card.project
    emit(project, "card.moved", actor: by,
      subject: ->(origin) { ref(card, "card", card.title, origin) },
      data: ->(origin) { { project: project_data(project, origin),
        card: { id: card.id.to_s, title: Link::ExternalLink.plain(card.title).to_s, url: url_for(card, origin) },
        from_column: Link::ExternalLink.plain(from).to_s, to_column: Link::ExternalLink.plain(to).to_s } })
  end

  # Someone answered a check-in's round: its question and how many have
  # answered this round, never what anyone wrote.
  def check_in_answered(answer, by:)
    check_in = answer.check_in
    project = check_in.project
    count = check_in.answers.where(asked_on: answer.asked_on).count
    emit(project, "check_in.answered", actor: by,
      subject: ->(origin) { ref(check_in, "check_in", check_in.question, origin) },
      data: ->(origin) { { project: project_data(project, origin),
        check_in: { id: check_in.id.to_s, question: Link::ExternalLink.plain(check_in.question).to_s, url: url_for(check_in, origin) },
        answered_count: [ count, 1 ].max } })
  end

  # A person here linked a project (or a card or to-do) to a record in the
  # connected app, or took the link away: link.created or link.deleted, with
  # empty data, so the peer mirrors it (SPEC §11.3, §12.2).
  # untitled: true leaves the record's title out (a declined link).
  def link_changed(link, type, by:, untitled: false)
    record = link.card || link.todo || link.project
    kind = { Card => "card", Todo => "todo", Project => "project" }.fetch(record.class)
    title = record.is_a?(Project) ? record.name : record.title unless untitled
    connection = link.connection
    return unless Link::Profile.emits?(connection.peer_app, type)

    write(connection, type, actor: by, cause: nil, links: [ link.record_ref ],
      subject: ->(origin) { ref(record, kind, title, origin) }, data: ->(_origin) { {} })
  end
end
