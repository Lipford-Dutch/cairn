# A pushed event from a peer (SPEC §8.2), checked in the order the spec
# gives: the connection's state, the timestamp window, the Standard Webhooks
# signature over the raw body bytes, the envelope and profile schemas, and
# that the body's id is the webhook-id. An id seen before is accepted and
# ignored. An event caused by one of Cairn's own is ignored (the loop guard).
#
# What a peer's event does here is small on purpose: a rapport deal event
# refreshes the cached chip of the projects linked to that deal, and
# link.created / link.deleted mirror a link a person made in the other app
# (a deal to a project, or a chat room to a project, card or to-do), which
# waits for Cairn's team to accept it. No event
# ever makes a card, starts an agent or carries CRM or chat content into
# Cairn's own records.
class Link::Inbound
  def initialize(connection, now: Time.current)
    @connection, @now = connection, now
  end

  # Raises Link::Error, or returns :accepted or :duplicate.
  def receive(raw_body, id:, timestamp:, signature:)
    raise Link::Error.new("scope_missing", "This connection may not push events here.", status: 403) unless @connection.granted_to_peer?("events:write")

    # A secret that can no longer be read (SECRET_KEY_BASE changed) checks nothing.
    secret = @connection.incoming_signing_secret
    raise Link::Error.new("signature_invalid", "No v1 signature in webhook-signature matches the body.", status: 401) if secret.blank?

    problem = Link::Signature.problem(secret: secret, id: id, timestamp: timestamp,
      signature: signature, body: raw_body, now: @now)
    if problem == "timestamp_out_of_window"
      raise Link::Error.new(problem, "webhook-timestamp must be Unix seconds within 300 seconds of now.", status: 401)
    elsif problem
      raise Link::Error.new(problem, "No v1 signature in webhook-signature matches the body.", status: 401)
    end

    envelope = parse(raw_body)
    raise invalid("The event's id must equal the webhook-id header.") unless envelope["id"] == id
    raise invalid("The event's source is not the app paired on this connection.") unless envelope["source"] == { "app" => @connection.peer_app, "instance_id" => @connection.peer_instance_id }

    record(envelope)
  end

  private
    def parse(raw_body)
      envelope = JSON.parse(raw_body)
      schema = Link::Profile.events_schema(@connection.peer_app)
      problems = Link::Schema.errors(schema, envelope)
      raise invalid("The event is not valid: #{problems.to_sentence}") if problems.any?

      envelope
    rescue JSON::ParserError
      raise invalid("The body is not JSON.")
    end

    # All or nothing: an event that could not be applied is not kept, so the
    # peer's next try is not taken for a duplicate.
    def record(envelope)
      @connection.transaction do
        received = @connection.received_events.create!(event_id: envelope["id"], event_type: envelope["type"], body: envelope.to_json)
        apply(envelope) unless own_cause?(envelope)
        received.update!(processed_at: Time.current)
      end
      :accepted
    rescue ActiveRecord::RecordNotUnique
      raise unless @connection.received_events.exists?(event_id: envelope["id"])

      :duplicate
    end

    def own_cause?(envelope)
      envelope["cause"].present? && Link::Event.exists?(event_id: envelope["cause"])
    end

    def apply(envelope)
      case envelope["type"]
      when "link.created" then mirror_link(envelope)
      when "link.deleted" then unmirror_link(envelope)
      when /\Adeal\./ then refresh_chips(envelope)
      end
    end

    # The peer linked one of its records (a deal, a company, a chat room) to a
    # Cairn project, card or to-do. Kept team-only, as every link is, and
    # pending: nothing of the project reaches the peer until a team member
    # who may change it accepts the link (Link::ExternalLink#accept!).
    def mirror_link(envelope)
      subject = envelope["subject"]
      target = cairn_target(envelope["links"].first) or return
      project, card, todo = target
      link = @connection.external_links.find_or_initialize_by(project: project, card: card, todo: todo,
        remote_type: subject["type"], remote_id: subject["id"])
      link.pending = true if link.new_record?
      link.update!(remote_app: subject["app"], remote_url: subject["url"], title: subject["title"].presence || link.title || subject["type"].titleize)
    rescue ActiveRecord::RecordInvalid => error
      Rails.logger.warn("Link: ignored link.created: #{error.message}")
    end

    def unmirror_link(envelope)
      subject = envelope["subject"]
      target = cairn_target(envelope["links"].first) or return
      project, card, todo = target
      @connection.external_links.where(project: project, card: card, todo: todo, remote_type: subject["type"], remote_id: subject["id"]).delete_all
    end

    # A deal changed: the chip on every project linked to it shows the new
    # title, company and stage. Value is never stored, even when sent.
    def refresh_chips(envelope)
      deal = envelope.dig("data", "deal") or return
      status = case envelope["type"]
      when "deal.won" then "Won"
      when "deal.lost" then "Lost"
      when "deal.stage_changed" then envelope.dig("data", "to_stage")
      else deal["stage"]
      end
      attributes = { title: deal["title"], status: status, preview_fetched_at: Time.current, preview_missing: false }
      attributes[:subtitle] = envelope.dig("data", "company", "name") if envelope["data"].key?("company")
      @connection.external_links.where(remote_type: "deal", remote_id: envelope.dig("subject", "id")).find_each { |link| link.update(attributes) }
    end

    # The Cairn project (and card or to-do) a link names, when it is on this
    # install's own address and exists.
    def cairn_target(ref)
      return unless ref && ref["app"] == Link::APP
      return unless ref["url"].to_s.start_with?("#{@connection.local_origin}/")

      case ref["type"]
      when "project"
        project = Project.find_by(id: ref["id"])
        [ project, nil, nil ] if project && !project.template?
      when "card"
        card = Card.not_trashed.find_by(id: ref["id"])
        [ card.project, card, nil ] if card && !card.project.template?
      when "todo"
        todo = Todo.not_trashed.find_by(id: ref["id"])
        [ todo.project, nil, todo ] if todo && !todo.project.template?
      end
    end

    def invalid(message)
      Link::Error.new("invalid_request", message, status: 400)
    end
end
