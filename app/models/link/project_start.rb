# Starts a Cairn project from a won deal in a connected CRM (SPEC §11.2),
# when a person there clicked Start project. The body is closed: a name, a
# template the Cairn owner allowed this connection (or none), people to add
# by email, and the deal. Cairn adds only active people who are on some
# project's team (never agents, never client-only accounts; the rest are
# listed as skipped without saying why), stores the deal as a team-only link
# and tells the peer with project.created. Once per deal: a deal this
# connection already started a project from answers with that project
# (created: false), whatever the Idempotency-Key.
class Link::ProjectStart
  def initialize(connection)
    @connection = connection
  end

  # Returns the answer (rapport-cairn-project-create-response). Raises Link::Error.
  def call(body)
    raise Link::Error.new("scope_missing", "This connection may not start projects.", status: 403) unless @connection.granted_to_peer?("projects:write")
    problems = Link::Schema.errors("rapport-cairn-project-create-request", body)
    raise Link::Error.new("invalid_request", "The project request is not valid: #{problems.to_sentence}", status: 400) if problems.any?
    deal = body["external_ref"]
    raise Link::Error.new("invalid_request", "The deal must be on the connected app's address.", status: 400) unless deal["url"].start_with?("#{@connection.peer_origin}/")

    owner = @connection.created_by
    Project.transaction do
      started = started_from(deal)
      next answer(started, deal, [], created: false) if started

      template = find_template(body["template_id"])
      project = Project.start(by: owner, name: body["name"], template: template)
      raise ActiveRecord::RecordInvalid, project unless project.persisted?

      skipped = add_members(project, body["member_emails"], by: owner)
      @connection.external_links.create!(project: project, remote_app: deal["app"], remote_type: deal["type"],
        remote_id: deal["id"], remote_url: deal["url"], title: deal["title"], visible_to_clients: false)
      Link::Outbox.project_created(project, template: template, only: @connection)
      answer(project, deal, skipped, created: true)
    end
  rescue ActiveRecord::RecordInvalid => error
    raise Link::Error.new("invalid_request", error.record.errors.full_messages.to_sentence.presence || "The project could not be started.", status: 400)
  rescue NotAllowed => error
    raise Link::Error.new("forbidden", "#{error.message.upcase_first}.", status: 403)
  end

  private
    # The project this connection already started from the deal, if any. A
    # link the CRM made from its side and Cairn's team has not accepted does
    # not count: answering with it would show the CRM a project it cannot see.
    def started_from(deal)
      @connection.external_links.accepted.for_project_level.includes(:project)
        .where(remote_type: deal["type"], remote_id: deal["id"]).order(:id).first&.project
    end

    def answer(project, deal, skipped, created:)
      { protocol: Link::PROTOCOL, created: created,
        project: Link::Outbox.ref(project, "project", project.name, @connection.local_origin).merge(title: Link::ExternalLink.plain(project.name).to_s),
        external_ref: deal, skipped_member_emails: skipped }
    end

    def find_template(id)
      return if id.nil?

      template = Project.templates.find_by(id: id) if @connection.allowed_template_ids.map(&:to_s).include?(id)
      template or raise Link::Error.new("forbidden", "That template is not one the Cairn owner allowed this connection to use.", status: 403)
    end

    def add_members(project, emails, by:)
      people = Member.active.person.where(email_address: emails.map { |email| email.strip.downcase }).index_by(&:email_address)
      emails.reject do |email|
        person = people[email.strip.downcase]
        next false unless person && (person.owner? || Membership.team.exists?(member: person))

        project.add_member!(person, by: by)
        true
      end
    end
end
