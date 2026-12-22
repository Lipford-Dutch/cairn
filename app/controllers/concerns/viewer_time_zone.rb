# The time zone of the browser asking, for what is laid out by day (the
# calendar's events). time_zone_controller.js keeps it in a cookie; without
# one, or with one Cairn does not know, it is Cairn's own zone.
module ViewerTimeZone
  extend ActiveSupport::Concern

  COOKIE = :cairn_time_zone

  private
    def viewer_time_zone
      @viewer_time_zone ||= ActiveSupport::TimeZone[cookies[COOKIE].to_s] || Time.zone
    end
end
