require "test_helper"
require "open3"

# scripts/desktop-version.rb on made-up installers, with stand-ins for the
# programs that read them.
class DesktopVersionTest < ActiveSupport::TestCase
  V = Cairn::VERSION
  OLD = "0.0.9"

  setup { @dir = File.realpath(Dir.mktmpdir) }
  teardown { FileUtils.remove_entry @dir }

  test "this commit's version is the tag's" do
    assert_checked true, "#{V}\n"
    assert_checked true, V, tag: "v#{V}"
    assert_checked false, "the tag is v#{OLD}, the version #{V}", tag: "v#{OLD}"
  end

  test "an unpacked Linux package, all of whose parts are this version" do
    assert_checked true, "is #{V} (2 read)", linux
    assert_checked false, "cairn-desktop --version is \"#{OLD}\", not #{V}", linux(program: OLD)
    assert_checked false, "version.rb is \"#{OLD}\", not #{V}", linux(server: OLD)
  end

  test "a second app beside the first is refused, whatever its version" do
    folder = linux
    put "linux/usr/lib/Cairn-#{OLD}/app/lib/cairn/version.rb", %(VERSION = "#{V}")
    assert_checked false, "not one lib/cairn/version.rb", folder
    assert_checked false, "not one lib/cairn/version.rb", put("empty/file", "").then { "#{@dir}/empty" }
  end

  test "the version of a .deb" do
    program "bin/dpkg-deb", V
    assert_checked true, "1 read", put("Cairn.deb", "")
    program "bin/dpkg-deb", OLD
    assert_checked false, "Version of", "#{@dir}/Cairn.deb"
  end

  test "both versions of a Windows installer, and of the program in it" do
    put "windows/resources/app/lib/cairn/version.rb", %(VERSION = "#{V}")
    put "windows/cairn-desktop.exe", ""
    installer = put("Cairn-setup.exe", "")
    program "bin/powershell", "#{V}\r\n#{V}\r"
    assert_checked true, "3 read", installer, "#{@dir}/windows"
    program "bin/powershell", "#{V}\r\n#{OLD}\r"
    assert_checked false, "ProductVersion of", installer
    program "bin/powershell", "#{OLD}\r\n#{V}\r"
    assert_checked false, "FileVersion of", "#{@dir}/windows"
    program "bin/powershell", ""
    assert_checked false, "is nil", installer
  end

  test "both versions of the Mac app, and of the program in it" do
    put "mac/Cairn.app/Contents/Resources/app/lib/cairn/version.rb", %(VERSION = "#{V}")
    program "mac/Cairn.app/Contents/MacOS/cairn-desktop", V
    program "bin/plutil", V
    assert_checked true, "4 read", "#{@dir}/mac"
    program "bin/plutil", OLD
    assert_checked false, "CFBundleShortVersionString of", "#{@dir}/mac"
  end

  test "what it cannot read is no pass" do
    program "bin/dpkg-deb", V, status: 1
    assert_checked false, "cannot run dpkg-deb", put("Cairn.deb", "")
    assert_checked false, "cannot tell the version", put("Cairn.AppImage", "")
  end

  private
    def put(name, text)
      File.join(@dir, name).tap do |path|
        FileUtils.mkpath File.dirname(path)
        File.write path, text
      end
    end

    def program(name, says, status: 0)
      put("#{name}.txt", "#{says}\n")
      File.chmod 0o755, put(name, "#!/bin/sh\ncat '#{@dir}/#{name}.txt'\nexit #{status}\n")
    end

    def linux(program: V, server: V)
      program("linux/usr/bin/cairn-desktop", program)
      put "linux/usr/lib/Cairn/resources/app/lib/cairn/version.rb", %(VERSION = "#{server}")
      "#{@dir}/linux"
    end

    def assert_checked(passes, says, *paths, tag: "")
      env = { "PATH" => "#{@dir}/bin:#{ENV["PATH"]}", "TAG" => tag }
      output, status = Open3.capture2e(env, RbConfig.ruby, "scripts/desktop-version.rb", *paths)
      assert_equal passes, status.success?, output
      assert_includes output, says
    end
end
