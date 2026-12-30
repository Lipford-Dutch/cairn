# Fails unless the desktop app that was built is the version this commit says it
# is, and the version of the tag, if there is one in TAG. A build cache can hold
# an older app; under the new name nothing else would tell.
#
#   desktop-version.rb                    prints the version of this commit
#   desktop-version.rb FILE-OR-FOLDER...  checks installers, and what they unpack to
require "find"

ROOT = File.expand_path("..", __dir__)

def fail!(what) = abort("version: FAIL: #{what}")

def read(*command)
  output = IO.popen(command, &:read)
  fail! "cannot run #{command.join(" ")}" unless $?.success?
  output.delete("\r").strip
end

def source(path, pattern) = File.read(File.join(ROOT, path))[pattern, 1] || fail!("no version in #{path}")

def said_by(file)
  command = "(Get-Item -LiteralPath '#{file}').VersionInfo | ForEach-Object { $_.FileVersion; $_.ProductVersion }"
  file_version, product_version = read("powershell", "-NoProfile", "-Command", command).split("\n").map(&:strip)
  { "FileVersion of #{file}" => file_version, "ProductVersion of #{file}" => product_version }
end

# Everything in an unpacked installer that says a version. There is one app in it.
def in_folder(folder)
  files = Find.find(folder, ignore_error: false).select { |file| File.file?(file) && !File.symlink?(file) }
  one = lambda do |what, pattern|
    found = files.grep(pattern)
    fail! "not one #{what} in #{folder}: #{found.join(", ")}" unless found.one?
    found.first
  end

  version_rb = one["lib/cairn/version.rb", %r{/lib/cairn/version\.rb\z}]
  program = one["cairn-desktop", %r{/cairn-desktop(\.exe)?\z}]
  said = { version_rb => File.read(version_rb)[/VERSION = "(.+?)"/, 1] }
  return said.merge(said_by(program)) if program.end_with?(".exe")

  if program.include?(".app/Contents/MacOS/")
    plist = File.expand_path("../Info.plist", File.dirname(program))
    %w[CFBundleShortVersionString CFBundleVersion].each do |key|
      said["#{key} of #{plist}"] = read("plutil", "-extract", key, "raw", plist)
    end
  end
  said.merge("#{program} --version" => read(program, "--version"))
end

version = source("lib/cairn/version.rb", /VERSION = "(.+?)"/)
{
  "desktop/src-tauri/tauri.conf.json" => /^  "version": "(.+?)"/,
  "desktop/src-tauri/Cargo.toml" => /^version = "(.+?)"/,
  "desktop/src-tauri/Cargo.lock" => /^name = "cairn-desktop"\nversion = "(.+?)"/
}.each do |path, pattern|
  other = source(path, pattern)
  fail! "#{path} says #{other}, lib/cairn/version.rb #{version}" unless other == version
end
tag = ENV["TAG"].to_s
fail! "the tag is #{tag}, the version #{version}" unless tag.empty? || tag == "v#{version}"

puts version if ARGV.empty?
ARGV.map { |path| path.tr("\\", "/") }.each do |path|
  said =
    if File.directory?(path) then in_folder(path)
    elsif path.end_with?(".exe") then said_by(path)
    elsif path.end_with?(".deb") then { "Version of #{path}" => read("dpkg-deb", "-f", path, "Version") }
    else fail! "cannot tell the version of #{path}"
    end
  said.each { |what, says| fail! "#{what} is #{says.inspect}, not #{version}" unless says == version }
  puts "version: PASS: #{path} is #{version} (#{said.size} read)"
end
