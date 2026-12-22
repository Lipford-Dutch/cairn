# Global cross-project calendar view ("Calendar"). Shows events and due-dated
# cards, steps, and to-dos across every project the signed-in member can see.
class CalendarsController < ApplicationController
  def show
    @view = params[:view] == "agenda" ? "agenda" : "grid"
    @grid = Calendar::Grid.new(
      Current.member,
      start_date: params[:start],
      weeks: Calendar::Grid::DEFAULT_WEEKS,
      filter: params[:filter],
      zone: viewer_time_zone
    )
    @active_feed = Current.member.calendar_feeds.active.find_by(project_id: nil)
    @new_feed_url = session.delete(:new_calendar_feed_url)
    @projects = access.projects.active.by_name
  end
end
