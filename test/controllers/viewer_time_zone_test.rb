require "test_helper"

# The browser's zone comes in a cookie (ViewerTimeZone); anything that is not
# a zone leaves the calendar in Cairn's own.
class ViewerTimeZoneTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    CalendarEvent.schedule(project: @project, by: members(:person), title: "Late call",
      starts_at: 1.day.from_now.utc.change(hour: 20), ends_at: 1.day.from_now.utc.change(hour: 21))
    @day = 1.day.from_now.utc.to_date
    sign_in_as members(:person)
  end

  test "the calendar and the project's home use the zone in the cookie" do
    { "UTC" => @day, "Asia/Tokyo" => @day + 1, "Mars/Olympus" => @day, "../../etc/passwd" => @day, "" => @day }.each do |zone, day|
      cookies[:cairn_time_zone] = zone
      get project_calendar_path(@project)
      assert_response :ok
      assert_select "#calendar-grid [data-date='#{day}'] .calendar-entry", text: /Late call/
      get project_path(@project)
      assert_select "#project-calendar .hub-card__row-head", text: /Late call\s+#{day.iso8601}/
    end
  end
end
