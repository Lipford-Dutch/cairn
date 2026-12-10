require "test_helper"
require "open3"

# Cairn::Deployment.time_zone: the zone Cairn's days and calendar run on.
class CairnTimeZoneTest < ActiveSupport::TestCase
  NOWHERE = "/nonexistent/localtime"

  def zone(env, localtime: NOWHERE, warnings: StringIO.new)
    Cairn::Deployment.time_zone(env, localtime: localtime, stderr: warnings)
  end

  def with_localtime(name)
    Dir.mktmpdir do |dir|
      target = File.join(dir, "zoneinfo", name)
      FileUtils.mkdir_p(File.dirname(target))
      File.write(target, "")
      link = File.join(dir, "localtime")
      File.symlink(target, link)
      yield link
    end
  end

  test "CAIRN_TIME_ZONE comes first, as an IANA name or a Rails one" do
    assert_equal "America/New_York", zone({ "CAIRN_TIME_ZONE" => " America/New_York ", "TZ" => "Europe/Paris" })
    assert_equal "Eastern Time (US & Canada)", zone({ "CAIRN_TIME_ZONE" => "Eastern Time (US & Canada)" })
  end

  test "a CAIRN_TIME_ZONE that is not a zone stops the boot and says what to set" do
    error = assert_raises(Cairn::Deployment::Missing) { zone({ "CAIRN_TIME_ZONE" => "America/Nowhere" }) }
    assert_match(/CAIRN_TIME_ZONE.*America\/Nowhere/, error.message)
  end

  test "then TZ, then the machine's own zone, then UTC" do
    with_localtime("America/Chicago") do |link|
      assert_equal "Europe/Paris", zone({ "CAIRN_TIME_ZONE" => "", "TZ" => ":Europe/Paris" }, localtime: link)
      assert_equal "America/Chicago", zone({}, localtime: link)
      assert_equal "America/Chicago", zone({ "TZ" => "" }, localtime: link)
    end
    assert_equal "UTC", zone({})
    with_localtime("Not/AZone") { |link| assert_equal "UTC", zone({}, localtime: link) }
  end

  test "a TZ that is not a zone is passed over with a warning" do
    warnings = StringIO.new
    with_localtime("America/Chicago") do |link|
      assert_equal "America/Chicago", zone({ "TZ" => "Mars/Olympus" }, localtime: link, warnings: warnings)
    end
    assert_match(/TZ.*Mars\/Olympus.*CAIRN_TIME_ZONE/, warnings.string)
  end

  test "the app boots in CAIRN_TIME_ZONE, and refuses a bad one" do
    run = ->(value) do
      Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_TIME_ZONE" => value }, RbConfig.ruby, Rails.root.join("bin/rails").to_s,
        "runner", "print Time.zone.tzinfo.identifier", chdir: Rails.root.to_s)
    end
    out, err, status = run.call("Pacific/Auckland")
    assert status.success?, err
    assert_equal "Pacific/Auckland", out.lines.last

    _, err, status = run.call("America/Nowhere")
    assert_not status.success?
    assert_match(/CAIRN_TIME_ZONE.*\(Cairn::Deployment::Missing\)/, err)
  end

  test "today and overdue follow the zone, not UTC midnight" do
    todo = todos(:nails)
    todo.update!(due_on: Date.new(2026, 12, 9))
    travel_to Time.utc(2026, 12, 10, 2, 0) do # still 9pm on the 9th in New York
      Time.use_zone("America/New_York") do
        assert_equal Date.new(2026, 12, 9), Date.current
        assert_not todo.overdue?
      end
      Time.use_zone("UTC") { assert todo.overdue? }
    end
  end
end
