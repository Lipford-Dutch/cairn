# Single-project calendar view. Shows events and due-dated cards, steps, and
# to-dos for @project. Non-members get 404 via ProjectScoped.
class Projects::CalendarsController < ApplicationController
  include ProjectScoped

  def show
    @view = params[:view] == "agenda" ? "agenda" : "grid"
    @grid = Calendar::Grid.new(
      Current.member,
      start_date: params[:start],
      weeks: Calendar::Grid::DEFAULT_WEEKS,
      project: @project,
      filter: params[:filter],
      zone: viewer_time_zone
    )
    @active_feed = Current.member.calendar_feeds.active.find_by(project_id: @project.id)
    @new_feed_url = session.delete(:new_calendar_feed_url)
  end
end
