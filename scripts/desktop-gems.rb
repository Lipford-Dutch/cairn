# Installs the gems of the desktop app's staged copy of Cairn so that it uses the
# openssl its bundled Ruby came with, not the newer gem Gemfile.lock names
# (web-push asks for any from 3.0). That gem, compiled on the build machine,
# links the build machine's OpenSSL by path, and the app then starts only on a
# computer with the same one (v0.5.0 on macOS needed Homebrew's openssl@4).
# Ruby's own carries OpenSSL and its certificates. Puma is built without
# OpenSSL for the same reason: the app serves plain HTTP on this computer only.
#
#   cd desktop/src-tauri/resources/app && ruby <repo>/scripts/desktop-gems.rb [bundled ruby]
#
# Changes only the staged copy. The Ruby that runs it compiles the gems; the
# bundled Ruby (the same one unless given) says which openssl it has.
require "fileutils"

BUNDLED = ARGV.fetch(0, RbConfig.ruby)
abort "desktop-gems: run this in the staged app" unless File.exist?("Gemfile.lock") && !File.exist?(".git")

version = IO.popen([ BUNDLED, "-e", <<~'RUBY' ], &:read).strip
  spec = Dir.glob("openssl-*.gemspec", base: Gem.default_specifications_dir).first
  print spec.to_s[/\Aopenssl-(.+)\.gemspec\z/, 1]
RUBY
abort "desktop-gems: the bundled Ruby has no openssl of its own" if version.empty?

ENV["PUMA_DISABLE_SSL"] = "1"
def bundle(*arguments)
  system(RbConfig.ruby, "-S", "bundle", *arguments) || abort("desktop-gems: bundle #{arguments.first} failed")
end

File.open("Gemfile", "a") { |gemfile| gemfile.puts "", %(gem "openssl", "#{version}") }
bundle "lock"
bundle "config", "set", "--local", "deployment", "true"
bundle "config", "set", "--local", "path", "vendor/bundle"
bundle "config", "set", "--local", "without", "development test"

# Bundler compiles even a gem Ruby comes with if it can download it, so every
# other gem is downloaded first and the install is told to look no further.
bundle "cache", "--no-install"
FileUtils.rm_f Dir.glob([ "vendor/cache/openssl-*.gem", "vendor/bundle/ruby/*/cache/openssl-*.gem" ])
bundle "install", "--local", "--jobs", "4"
FileUtils.rm_rf "vendor/cache"

left = Dir.glob("vendor/bundle/ruby/*/{gems,extensions/*/*}/openssl-*")
abort "desktop-gems: an openssl was installed: #{left.join(", ")}" if left.any?
puts "desktop-gems: using Ruby's own openssl #{version}"
