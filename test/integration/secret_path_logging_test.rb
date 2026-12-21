require "test_helper"

# A share link's or calendar feed's secret is in its path, and the request log
# writes the path: it must be written as [FILTERED] there, as an agent token
# is (AgentTokenSecrecyTest).
class SecretPathLoggingTest < ActionDispatch::IntegrationTest
  setup do
    @log = StringIO.new
    @logger = ActiveSupport::Logger.new(@log)
    Rails.logger.broadcast_to(@logger)
  end

  teardown { Rails.logger.stop_broadcasting_to(@logger) }

  test "share link and calendar feed tokens are not in the log" do
    _link, share = ShareLink.issue!(shareable: cards(:frame_walls), by: members(:person))
    _feed, feed = CalendarFeed.issue!(member: members(:person))

    get share_path(token: share)
    assert_response :success
    get calendar_feed_ics_path(token: feed)
    assert_response :success

    assert_includes @log.string, %(Started GET "/s/[FILTERED]")
    assert_includes @log.string, %(Started GET "/calendar/feeds/[FILTERED].ics")
    [ share, feed ].each do |token|
      assert_not_includes @log.string, token
      assert_not_includes @log.string, token.split("_", 2).last
    end
  end

  test "the paths filtered, and the ones left alone" do
    {
      "/s/cairnshare_abc" => "/s/[FILTERED]",
      "/calendar/feeds/cairncal_abc.ics" => "/calendar/feeds/[FILTERED].ics",
      "/calendar/feeds/12" => "/calendar/feeds/12",
      "/join/abc--def" => "/join/[FILTERED]",
      "/password_resets/abc--def/edit" => "/password_resets/[FILTERED]/edit",
      "/password_resets/new" => "/password_resets/new",
      "/projects/3/cards/4?token=[FILTERED]" => "/projects/3/cards/4?token=[FILTERED]"
    }.each { |path, logged| assert_equal logged, SecretPathLogger.filter(path), path }
  end
end
