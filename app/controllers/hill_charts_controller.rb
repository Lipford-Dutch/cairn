# A project's hill chart: where each to-do list and board sits between
# figuring it out and making it happen. Anyone on the project sees it; those
# who may change the project move the points.
class HillChartsController < ApplicationController
  include ProjectScoped

  def show
    @hill_chart = HillChart.new(@project)
  end

  def update
    trackable = HillChart.new(@project).find_trackable(params[:trackable])
    point = HillChartPoint.place(trackable: trackable, by: Current.member,
      position: params[:position], color: params[:color])

    respond_to do |format|
      if point.persisted? && point.errors.empty?
        format.html { redirect_to project_hill_chart_path(@project), notice: "#{trackable.name} moved on the hill.", status: :see_other }
        format.json { render json: { position: point.position, previous_position: point.previous_position } }
      else
        format.html { redirect_to project_hill_chart_path(@project), alert: point.errors.full_messages.to_sentence, status: :see_other }
        format.json { render json: { errors: point.errors.full_messages }, status: :unprocessable_entity }
      end
    end
  end
end
