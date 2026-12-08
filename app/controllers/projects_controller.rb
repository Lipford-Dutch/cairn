# Your projects: the list, starting one, its home page, and renaming it.
class ProjectsController < ApplicationController
  before_action :set_project, only: %i[ show edit update ]

  def index
    @projects = access.projects.active.by_name.includes(memberships: { member: :owned_by }).to_a
    @pinned_ids = Current.member.pins.pluck(:project_id)
    @project_summary = Project::IndexSummary.for(@projects)
  end

  def show
    @memberships = @project.memberships.includes(:member).joins(:member).merge(Member.by_name)
  end

  def new
    @project = Project.new
    @templates = available_templates
  end

  def create
    template = available_templates.find(params[:template_id]) if params[:template_id].present?
    @project = Project.start(by: Current.member, template: template, **project_params.slice(:name, :description))
    @templates = available_templates
    if @project.persisted?
      redirect_to @project, notice: "Project started."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@project)
  end

  def update
    if @project.revise(by: Current.member, **project_params)
      redirect_to @project, notice: "Project saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_project
      @project = access.projects.find(params[:id])
    end

    # The tools list comes as checkboxes with a blank sentinel, so turning
    # every box off still sends the key.
    def project_params
      attributes = params.expect(project: [ :name, :description, enabled_tools: [] ]).to_h.symbolize_keys
      attributes[:enabled_tools] = attributes[:enabled_tools].compact_blank if attributes.key?(:enabled_tools)
      attributes
    end

    # Templates the member can see and so may start from.
    def available_templates
      access.projects.active.templates.by_name
    end
end
