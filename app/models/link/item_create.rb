# "Send to Cairn…" (SPEC §12.3): a person in a connected chat clicked it on a
# message or thread, and the chat asks for a card or a to-do in a Cairn
# project linked to one of its rooms. The body is closed: a kind, a title, an
# optional column or list, and the message or thread it came from, which
# Cairn keeps on the new item as a team-only link.
#
# Nothing here starts an agent. A connection never passes Access#start?; a
# card goes only into a column with no automation (a column that assigns and
# starts an agent, or opens a vote, when a card arrives is refused, and the
# default skips them); nobody is assigned; and the chat's text is a title,
# never a prompt. The item is made in the name of the person who paired the
# app (as Link::ProjectStart does), so Access checks it as theirs, and its
# activity says it came via the chat. A to-do never goes into a list shown
# to clients.
class Link::ItemCreate
  def initialize(connection)
    @connection = connection
  end

  # Returns the answer (cairn-techat-item-create-response). Raises Link::Error.
  def call(project_id, body)
    raise error("scope_missing", "This connection may not add cards or to-dos.", 403) unless @connection.granted_to_peer?("items:write")
    problems = Link::Schema.errors("cairn-techat-item-create-request", body)
    raise error("invalid_request", "The item request is not valid: #{problems.to_sentence}", 400) if problems.any?
    raise error("invalid_request", "project_id in the body must be the project in the path.", 400) unless body["project_id"] == project_id.to_s
    source = body["external_ref"]
    unless source["app"] == @connection.peer_app && source["url"].start_with?("#{@connection.peer_origin}/")
      raise error("invalid_request", "The message or thread must be on the connected app's address.", 400)
    end

    project = linked_project(project_id)
    raise error("forbidden", "That project is archived, so nothing can be added to it.", 403) if project.archived?

    by = @connection.created_by
    item = nil
    Project.transaction do
      item = body["kind"] == "card" ? add_card(project, body, by) : add_todo(project, body, by)
      raise ActiveRecord::RecordInvalid, item unless item.persisted?

      Event.where(eventable: item, action: "created").update_all(link_connection_id: @connection.id)

      @connection.external_links.create!(project: project, (item.is_a?(Card) ? :card : :todo) => item,
        remote_app: source["app"], remote_type: source["type"], remote_id: source["id"], remote_url: source["url"],
        title: source["title"], visible_to_clients: false)
    end

    origin = @connection.local_origin
    { protocol: Link::PROTOCOL, created: true,
      item: Link::Outbox.ref(item, body["kind"], item.title, origin).merge(title: Link::ExternalLink.plain(item.title).to_s),
      project: Link::Outbox.ref(project, "project", project.name, origin).merge(title: Link::ExternalLink.plain(project.name).to_s),
      external_ref: source, visible_to_clients: false }
  rescue ActiveRecord::RecordInvalid => invalid
    raise error("invalid_request", invalid.record.errors.full_messages.to_sentence.presence || "The item could not be added.", 400)
  rescue NotAllowed => refused
    raise error("forbidden", "#{refused.message.upcase_first}.", 403)
  end

  private
    # A project this connection may add to: one linked to one of its rooms.
    # A project that does not exist and one not linked look the same.
    def linked_project(id)
      project = Project.find_by(id: id) if id.to_s.match?(/\A\d{1,19}\z/)
      linked = project && !project.template? &&
        @connection.external_links.accepted.chat_rooms.for_project_level.exists?(project: project)
      linked ? project : raise(error("not_found", "No project linked to this connection has that id.", 404))
    end

    def add_card(project, body, by)
      column = body["target_id"] ? chosen_column(project, body["target_id"]) : default_column(project)
      column.add_card(by: by, title: body["title"])
    end

    def chosen_column(project, id)
      column = Column.in_project(project).find_by(id: id) or raise error("invalid_request", "target_id is not a column in that project.", 400)
      if column.automation
        raise error("forbidden", "That column runs an automation when a card arrives; send to a column without one.", 403)
      end
      column
    end

    # The first column, board by board, that runs no automation.
    def default_column(project)
      columns = Column.in_project(project).where.missing(:automation).reorder("boards.id", "columns.position", "columns.id")
      columns.first or raise error("forbidden", "Every column in that project runs an automation; add one without, or choose a to-do.", 403)
    end

    # Never into a list shown to clients: what was written in chat is the team's.
    def add_todo(project, body, by)
      lists = TodoList.where(project: project).active
      list = if body["target_id"]
        lists.find_by(id: body["target_id"]) or raise error("invalid_request", "target_id is not an open to-do list in that project.", 400)
      else
        lists.where(visible_to_clients: false).ordered.first or raise error("invalid_request", "That project has no open to-do list kept from clients.", 400)
      end
      raise error("forbidden", "That list is shown to clients; send to a list kept for the team.", 403) if list.visible_to_clients?

      list.add_todo(by: by, title: body["title"])
    end

    def error(code, message, status)
      Link::Error.new(code, message, status: status)
    end
end
