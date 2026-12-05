require "test_helper"
require "open3"

# bin/dev starts the server from any folder, as bin/setup and bin/cairn do.
class BinDevTest < ActiveSupport::TestCase
  test "bin/dev runs from outside the repository" do
    Dir.mktmpdir do |elsewhere|
      out, err, status = Open3.capture3({ "RAILS_ENV" => "test" }, RbConfig.ruby, Rails.root.join("bin/dev").to_s, "--help", chdir: elsewhere)
      assert status.success?, err
      assert_match(/rails server/, out)
    end
  end
end
