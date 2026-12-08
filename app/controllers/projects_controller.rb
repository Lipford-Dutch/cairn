# Your projects: the list, starting one, its home page, and renaming it.
class ProjectsController < ApplicationController
  before_action :set_project, only: %i[ show edit update ]

  # Every active project, or with ?folder= those in one folder. Folders show
  # above the projects that are in none (v0.4.1).
  def index
    @projects = access.projects.active.by_name
      .includes(memberships: { member: [ :owned_by, { avatar_attachment: :blob } ] }).to_a
    @pinned_ids = Current.member.pins.pluck(:project_id)
    team_ids = access.team_projects.ids.to_set
    @folders = access.folders.ordered.to_a
    @folder = @folders.find { |folder| folder.id.to_s == params[:folder].to_s } if params[:folder].present?
    raise ActiveRecord::RecordNotFound if params[:folder].present? && @folder.nil?

    @folder_counts = @projects.filter_map(&:project_folder_id).tally
    @project_summary = Project::IndexSummary.for(@projects.select { |project| team_ids.include?(project.id) })
  end

  def show
    @memberships = @project.memberships.includes(:member).joins(:member).merge(Member.by_name)
  end

  def new
    @project = Project.new(project_folder_id: access.folders.find_by(id: params[:folder])&.id)
    @templates = available_templates
    @folders = access.folders.ordered
  end

  def create
    template = available_templates.find(params[:template_id]) if params[:template_id].present?
    @project = Project.start(by: Current.member, template: template,
      **project_params.slice(:name, :description, :project_folder_id))
    @templates = available_templates
    @folders = access.folders.ordered
    if @project.persisted?
      redirect_to @project, notice: "Project started."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@project)
    @folders = access.folders.ordered
  end

  def update
    if @project.revise(by: Current.member, **project_params)
      redirect_to @project, notice: "Project saved."
    else
      @folders = access.folders.ordered
      render :edit, status: :unprocessable_entity
    end
  end

  private
    # A client (v0.4) reaches the project's page and nothing else here.
    def set_project
      @project = access.projects.find(params[:id])
      raise ActiveRecord::RecordNotFound if action_name != "show" && access.client_on?(@project)
    end

    # The tools list comes as checkboxes with a blank sentinel, so turning
    # every box off still sends the key.
    def project_params
      attributes = params.expect(project: [ :name, :description, :project_folder_id, enabled_tools: [] ]).to_h.symbolize_keys
      attributes[:enabled_tools] = attributes[:enabled_tools].compact_blank if attributes.key?(:enabled_tools)
      attributes
    end

    # Templates the member can see and so may start from.
    def available_templates
      access.projects.active.templates.by_name
    end
end
