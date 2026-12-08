# Managing project-scoped card labels.
class LabelsController < ApplicationController
  include ProjectScoped

  before_action :set_label, only: %i[ update destroy ]

  def index
    @labels = @project.labels.by_name
    @label = @project.labels.new
  end

  def create
    @label = Label.create_for(project: @project, by: Current.member, **label_params)
    if @label.persisted?
      redirect_to project_labels_path(@project), notice: "Label added.", status: :see_other
    else
      @labels = @project.labels.by_name
      render :index, status: :unprocessable_entity
    end
  end

  def update
    if @label.revise(by: Current.member, **label_params)
      redirect_to project_labels_path(@project), notice: "Label saved.", status: :see_other
    else
      @labels = @project.labels.by_name
      render :index, status: :unprocessable_entity
    end
  end

  def destroy
    @label.remove(by: Current.member)
    redirect_to project_labels_path(@project), notice: "Label deleted.", status: :see_other
  end

  private
    def set_label
      @label = @project.labels.find(params[:id])
    end

    def label_params
      params.expect(label: [ :name, :color ]).to_h.symbolize_keys
    end
end
