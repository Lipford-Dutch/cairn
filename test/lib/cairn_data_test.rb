require "test_helper"
require "open3"
require "tmpdir"

# Boots the app in a fresh process with CAIRN_DATA set and checks that every
# database and the Active Storage root resolve inside it.
class CairnDataTest < ActiveSupport::TestCase
  SCRIPT = <<~RUBY
    configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env)
    configs.each { |c| puts "CAIRN db " + File.expand_path(c.database) }
    puts "CAIRN files " + ActiveStorage::Blob.service.root.to_s
  RUBY

  def boot(env, data_dir)
    vars = { "CAIRN_DATA" => data_dir, "RAILS_ENV" => env, "SECRET_KEY_BASE_DUMMY" => "1" }
    out, err, status = Open3.capture3(vars, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", SCRIPT, chdir: Rails.root.to_s)
    assert status.success?, "boot failed in #{env}: #{err}"
    # Boot can print warnings (e.g. no libvips), so read only our own lines.
    out.lines.grep(/\ACAIRN /).map { |line| line.chomp.delete_prefix("CAIRN ").split(" ", 2) }
  end

  %w[test production].each do |env|
    test "#{env}: databases and stored files live under CAIRN_DATA" do
      Dir.mktmpdir do |dir|
        data = File.realpath(dir)
        paths = boot(env, data)

        assert_equal (env == "production" ? 4 : 1), paths.count { |kind, _| kind == "db" }
        assert_includes paths.map(&:first), "files"
        paths.each do |kind, path|
          assert path.start_with?(data + "/"), "#{kind} #{path} is not under #{data}"
        end
      end
    end
  end
end
