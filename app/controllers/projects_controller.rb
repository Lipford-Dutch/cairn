# Your projects: the list, starting one, its home page, and renaming it.
class ProjectsController < ApplicationController
  before_action :set_project, only: %i[ show edit update ]

  def index
    @projects = access.projects.active.by_name.includes(memberships: { member: :owned_by }).to_a
    @pinned_ids = Current.member.pins.pluck(:project_id)
    team_ids = access.team_projects.ids.to_set
    @project_summary = Project::IndexSummary.for(@projects.select { |project| team_ids.include?(project.id) })
  end

  def show
    @memberships = @project.memberships.includes(:member).joins(:member).merge(Member.by_name)
  end

  def new
    @project = Project.new
  end

  def create
    @project = Project.start(by: Current.member, **project_params)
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
    # A client (v0.4) reaches the project's page and nothing else here.
    def set_project
      @project = access.projects.find(params[:id])
      raise ActiveRecord::RecordNotFound if action_name != "show" && access.client_on?(@project)
    end

    def project_params
      params.expect(project: [ :name, :description ]).to_h.symbolize_keys
    end
end
