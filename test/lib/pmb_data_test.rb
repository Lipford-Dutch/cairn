require "test_helper"
require "open3"
require "tmpdir"

# Boots the app in a fresh process with PMB_DATA set and checks that every
# database and the Active Storage root resolve inside it.
class PmbDataTest < ActiveSupport::TestCase
  SCRIPT = <<~RUBY
    configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env)
    configs.each { |c| puts "PMB db " + File.expand_path(c.database) }
    puts "PMB files " + ActiveStorage::Blob.service.root.to_s
  RUBY

  def boot(env, data_dir)
    vars = { "PMB_DATA" => data_dir, "RAILS_ENV" => env, "SECRET_KEY_BASE_DUMMY" => "1" }
    out, err, status = Open3.capture3(vars, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", SCRIPT, chdir: Rails.root.to_s)
    assert status.success?, "boot failed in #{env}: #{err}"
    # Boot can print warnings (e.g. no libvips), so read only our own lines.
    out.lines.grep(/\APMB /).map { |line| line.chomp.delete_prefix("PMB ").split(" ", 2) }
  end

  %w[test production].each do |env|
    test "#{env}: databases and stored files live under PMB_DATA" do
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
