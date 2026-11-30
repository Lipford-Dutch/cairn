require "test_helper"
require "open3"

# Runs bin/cairn as a subprocess, the way a person does.
class CairnCommandTest < ActiveSupport::TestCase
  BIN = Rails.root.join("bin/cairn").to_s

  def run_cairn(*args)
    Open3.capture3(RbConfig.ruby, BIN, *args)
  end

  test "version prints the version" do
    out, _err, status = run_cairn("version")
    assert status.success?
    assert_equal "cairn #{Cairn::VERSION}\n", out
  end

  test "help and no arguments print usage and exit 0" do
    [ [], [ "help" ] ].each do |args|
      out, _err, status = run_cairn(*args)
      assert status.success?, "bin/cairn #{args.join(' ')} should exit 0"
      assert_match(/Usage: bin\/cairn/, out)
    end
  end

  test "an unknown command prints usage to stderr and exits 2" do
    out, err, status = run_cairn("nonsense")
    assert_equal 2, status.exitstatus
    assert_empty out
    assert_match(/Usage: bin\/cairn/, err)
  end
end
