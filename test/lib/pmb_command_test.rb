require "test_helper"
require "open3"

# Runs bin/pmb as a subprocess, the way a person does.
class PmbCommandTest < ActiveSupport::TestCase
  BIN = Rails.root.join("bin/pmb").to_s

  def run_pmb(*args)
    Open3.capture3(RbConfig.ruby, BIN, *args)
  end

  test "version prints the version" do
    out, _err, status = run_pmb("version")
    assert status.success?
    assert_equal "pmb #{Pmb::VERSION}\n", out
  end

  test "help and no arguments print usage and exit 0" do
    [ [], [ "help" ] ].each do |args|
      out, _err, status = run_pmb(*args)
      assert status.success?, "bin/pmb #{args.join(' ')} should exit 0"
      assert_match(/Usage: bin\/pmb/, out)
    end
  end

  test "an unknown command prints usage to stderr and exits 2" do
    out, err, status = run_pmb("nonsense")
    assert_equal 2, status.exitstatus
    assert_empty out
    assert_match(/Usage: bin\/pmb/, err)
  end
end
