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
    def set_project
      @project = access.projects.find(params[:id])
    end

    def project_params
      params.expect(project: [ :name, :description ]).to_h.symbolize_keys
    end
end
