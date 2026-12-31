# Fails unless the desktop app that was built is the version this commit says it
# is, and the version of the tag, if there is one in TAG, and was built from the
# commit in CAIRN_COMMIT. A build cache can hold an older app, even one of the same
# version; under the new name nothing else would tell.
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

# In a shell without a UTF-8 LANG, Ruby takes files for ASCII.
def text(path) = File.read(path, encoding: "UTF-8")

def source(path, pattern) = text(File.join(ROOT, path))[pattern, 1] || fail!("no version in #{path}")

def expect(what, says, wanted)
  fail! "#{what} is #{says.inspect}, not #{wanted}" unless says == wanted
  @read += 1
end

def exe(file)
  command = "(Get-Item -LiteralPath '#{file}').VersionInfo | ForEach-Object { $_.FileVersion; $_.ProductVersion }"
  file_version, product_version = read("powershell", "-NoProfile", "-Command", command).split("\n").map(&:strip)
  expect "FileVersion of #{file}", file_version, VERSION
  expect "ProductVersion of #{file}", product_version, VERSION
end

# Everything in an unpacked installer that says what it is. There is one app in it.
def folder(path)
  fail! "CAIRN_COMMIT does not say what commit this was built from" unless COMMIT.match?(/\A\h{40}\z/)

  files = Find.find(path, ignore_error: false).select { |file| File.file?(file) && !File.symlink?(file) }
  one = lambda do |what, pattern|
    found = files.grep(pattern)
    fail! "not one #{what} in #{path}: #{found.join(", ")}" unless found.one?
    found.first
  end

  version_rb = one["lib/cairn/version.rb", %r{/lib/cairn/version\.rb\z}]
  expect version_rb, text(version_rb)[/VERSION = "(.+?)"/, 1], VERSION
  revision = File.expand_path("../../REVISION", File.dirname(version_rb))
  expect revision, (text(revision).strip if File.exist?(revision)), COMMIT

  program = one["cairn-desktop", %r{/cairn-desktop(\.exe)?\z}]
  exe(program) if program.end_with?(".exe")
  expect "#{program} --version", read(program, "--version"), "#{VERSION} #{COMMIT}"
  return unless program.include?(".app/Contents/MacOS/")

  plist = File.expand_path("../Info.plist", File.dirname(program))
  %w[CFBundleShortVersionString CFBundleVersion].each do |key|
    expect "#{key} of #{plist}", read("plutil", "-extract", key, "raw", plist), VERSION
  end
end

VERSION = source("lib/cairn/version.rb", /VERSION = "(.+?)"/)
COMMIT = ENV["CAIRN_COMMIT"].to_s
{
  "desktop/src-tauri/tauri.conf.json" => /^  "version": "(.+?)"/,
  "desktop/src-tauri/Cargo.toml" => /^version = "(.+?)"/,
  "desktop/src-tauri/Cargo.lock" => /^name = "cairn-desktop"\nversion = "(.+?)"/
}.each do |path, pattern|
  other = source(path, pattern)
  fail! "#{path} says #{other}, lib/cairn/version.rb #{VERSION}" unless other == VERSION
end
tag = ENV["TAG"].to_s
fail! "the tag is #{tag}, the version #{VERSION}" unless tag.empty? || tag == "v#{VERSION}"

puts VERSION if ARGV.empty?
ARGV.map { |path| path.tr("\\", "/") }.each do |path|
  @read = 0
  built_from = " of commit #{COMMIT}" if File.directory?(path)
  if File.directory?(path) then folder(path)
  elsif path.end_with?(".exe") then exe(path)
  elsif path.end_with?(".deb") then expect("Version of #{path}", read("dpkg-deb", "-f", path, "Version"), VERSION)
  else fail! "cannot tell the version of #{path}"
  end
  puts "version: PASS: #{path} is #{VERSION}#{built_from} (#{@read} read)"
end
