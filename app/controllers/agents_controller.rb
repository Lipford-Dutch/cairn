# The Agents page: a person's own agents (the install's owner sees everyone's,
# by owner), what each is doing, its settings and token, their connectors and
# personal access tokens, and how to connect. Adding and revoking an agent,
# and changing one, post here. A token is shown once, on the page the add or
# rotate returns; it is never put in a redirect, the flash or the log.
class AgentsController < ApplicationController
  before_action :refuse_client_only, only: :index

  def index
    @agents = (Current.member.owner? ? Member.agent : Current.member.agents).active
      .includes(:owned_by, :agent_tokens, :starters).by_name.to_a
    @agents_by_owner = @agents.group_by(&:owned_by).sort_by { |owner, _| [ owner == Current.member ? 0 : 1, owner.name, owner.id ] }
    ids = @agents.map(&:id)
    @work = WorkRequest.unfinished.where(agent_id: ids).includes(:project).order(:created_at, :id).group_by(&:agent_id)
    on = Membership.where(member_id: ids).joins(:project).merge(Project.active)
    visible = access.projects.active.select(:id)
    @projects = on.where(project_id: visible).includes(:project).group_by(&:member_id)
      .transform_values { |memberships| memberships.map(&:project).sort_by { |project| [ project.name.downcase, project.id ] } }
    @hidden_project_counts = on.where.not(project_id: visible).group(:member_id).count
    @team_projects = access.team_projects.active.by_name
    @connector_tokens = Current.member.connector_tokens.active.order(:name, :id)
    @access_tokens = Current.member.access_tokens.active.newest_first
  end

  def create
    @agent, @token = Member.add_agent!(owner: Current.member, by: Current.member, **agent_params)
    response.headers["Cache-Control"] = "no-store"
    render :created, status: :created
  rescue ActiveRecord::RecordInvalid => error
    redirect_to agents_path, alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  def rotate
    @agent = Member.agent.find(params[:id])
    @token = @agent.rotate_token!(by: Current.member)
    @rotated = true
    response.headers["Cache-Control"] = "no-store"
    render :created, status: :ok
  end

  # Its name, whether its token is read-only, and whether it may start
  # projects of its own: whichever of them is sent.
  def update
    agent = Member.agent.find(params[:id])
    changes = params.expect(agent: [ :name, :read_only, :create_project ])
    notices = []
    if changes.key?(:name) || changes.key?(:read_only)
      read_only = (boolean(changes[:read_only]) if changes.key?(:read_only))
      agent.change_agent!(by: Current.member, name: changes[:name], read_only: read_only)
      notices << "Renamed to #{agent.name}." if agent.saved_change_to_name?
      notices << (read_only ? "#{agent.name} is read-only." : "#{agent.name} can read and change.") unless read_only.nil?
    end
    if changes.key?(:create_project)
      allowed = boolean(changes[:create_project])
      agent.allow_projects!(allowed, by: Current.member)
      notices << "#{agent.name} may #{"not " unless allowed}start projects."
    end
    redirect_to agents_path(anchor: helpers.dom_id(agent)), notice: notices.join(" ").presence, status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    redirect_to agents_path(anchor: helpers.dom_id(agent)), alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  def destroy
    agent = Member.agent.find(params[:id])
    agent.revoke!(by: Current.member)
    redirect_back_or_to agents_path, notice: "#{agent.name} is revoked.", status: :see_other
  end

  private
    def refuse_client_only
      # A client-only account's agents and tokens would see nothing: agents
      # work only where their owner is on the team.
      raise NotAllowed if access.client_only?
    end

    def agent_params
      permitted = params.require(:agent).permit(:name, :read_only, :create_project, :all_projects, project_ids: [])
      project_ids = Array(permitted[:project_ids]).compact_blank
      project_ids |= access.team_projects.active.ids.map(&:to_s) if boolean(permitted[:all_projects])
      {
        name: permitted[:name],
        read_only: boolean(permitted[:read_only]),
        create_project: boolean(permitted[:create_project]),
        project_ids: project_ids
      }
    end

    def boolean(value)
      ActiveModel::Type::Boolean.new.cast(value) || false
    end
end
