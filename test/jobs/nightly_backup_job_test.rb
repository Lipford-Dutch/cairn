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

  test "config/recurring.yml schedules NightlyBackupJob in production" do
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml"))
    entry = recurring.dig("production", "nightly_backup")
    assert_not_nil entry
    assert_equal "NightlyBackupJob", entry["class"]
    assert_match(/every day/, entry["schedule"])
  end
end
