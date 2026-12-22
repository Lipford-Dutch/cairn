# The time zone of the browser asking, for what is laid out by day (the
# calendar's events). time_zone_controller.js keeps it in a cookie; without
# one, or with one Cairn does not know, it is Cairn's own zone.
module ViewerTimeZone
  extend ActiveSupport::Concern

  COOKIE = :cairn_time_zone

  # What the cookie says, or "" when it is not text at all.
  def self.sent(cookies)
    cookies[COOKIE].to_s.then { |value| value.valid_encoding? ? value : "" }
  end

  private
    def viewer_time_zone
      @viewer_time_zone ||= ActiveSupport::TimeZone[ViewerTimeZone.sent(cookies)] || Time.zone
    end
end
