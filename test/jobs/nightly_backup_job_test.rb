require "test_helper"
require "yaml"

class NightlyBackupJobTest < ActiveJob::TestCase
  test "perform writes a valid nightly backup into CAIRN_DATA/backups/" do
    Dir.mktmpdir("cairn-nightly-job") do |data|
      with_env("CAIRN_DATA" => data) do
        assert_nil Cairn::Backup.latest_nightly

        result = NightlyBackupJob.perform_now
        assert File.file?(result[:path])
        assert_operator result[:bytes], :>, 0

        latest = Cairn::Backup.latest_nightly
        assert_not_nil latest
        assert_equal 1, latest.count
        assert_equal result[:bytes], latest.bytes
      end
    end
  end

  test "a missed night is made up for within the hour, and one made is not made twice" do
    Dir.mktmpdir("cairn-nightly-job") do |data|
      with_env("CAIRN_DATA" => data) do
        travel_to Time.zone.local(2026, 12, 22, 17, 23)
        assert NightlyBackupJob.perform_now(only_when_due: true), "none yet"
        assert_nil NightlyBackupJob.perform_now(only_when_due: true)
        travel_to Time.zone.local(2026, 12, 23, 3, 23)
        assert_nil NightlyBackupJob.perform_now(only_when_due: true), "tonight's may still be running"
        travel_to Time.zone.local(2026, 12, 23, 9, 23)
        assert NightlyBackupJob.perform_now(only_when_due: true)
        assert_equal 2, Cairn::Backup.nightly_backups.size
      end
    end
    entry = YAML.load_file(Rails.root.join("config/recurring.yml")).dig("production", "missed_nightly_backup")
    assert_equal [ "NightlyBackupJob", [ { "only_when_due" => true } ] ], entry.values_at("class", "args")
  end

  test "config/recurring.yml schedules NightlyBackupJob in production" do
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml"))
    entry = recurring.dig("production", "nightly_backup")
    assert_not_nil entry
    assert_equal "NightlyBackupJob", entry["class"]
    assert_match(/every day/, entry["schedule"])
  end
end
