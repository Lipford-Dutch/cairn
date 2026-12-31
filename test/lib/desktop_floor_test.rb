require "test_helper"
require "open3"

# scripts/desktop-floor.rb, with stand-ins for the programs that read a file.
class DesktopFloorTest < ActiveSupport::TestCase
  setup do
    @dir = Dir.mktmpdir
    FileUtils.mkpath "#{@dir}/bin"
    FileUtils.mkpath "#{@dir}/app/Contents"
    File.binwrite "#{@dir}/app/linux", "\x7FELF"
    File.write "#{@dir}/app/words", "not a program"
    says "file", "Mach-O 64-bit bundle arm64"
  end

  teardown { FileUtils.remove_entry @dir }

  test "a Linux file may need what Ubuntu 24.04 has and nothing newer" do
    needs "GLIBC_2.39", "GLIBCXX_3.4.33", "CXXABI_1.3.15", "GLIBC_ABI_DT_RELR"
    assert_floor true, "checked 1 native files"

    %w[GLIBC_2.43 GLIBC_2.39.1 GLIBCXX_3.4.34 CXXABI_1.3.16 GLIBC_ABI_GNU2_TLS].each do |version|
      needs "GLIBC_2.2.5", version
      assert_floor false, "app/linux needs #{version.sub("_", " ")}"
    end
  end

  test "a Mac file may be made for macOS 15.0 or older" do
    mac_file
    { "10.13" => true, "15.0" => true, "15.4" => false, "26.0" => false }.each do |version, passes|
      says "otool", "cmd LC_BUILD_VERSION\n  cmdsize 32\n platform 1\n    minos #{version}\n"
      assert_floor passes, passes ? "checked 1 native files" : "app/mac needs macOS #{version}"
    end
    says "otool", "no such command in here"
    assert_floor false, "app/mac needs no macOS version"
  end

  test "the Mac app declares macOS 15.0" do
    mac_file
    says "otool", "cmd LC_BUILD_VERSION\n  cmdsize 32\n platform 1\n    minos 15.0\n"
    File.write "#{@dir}/app/Contents/Info.plist", ""
    says "plutil", "15.0"
    assert_floor true, "checked 1 native files"
    says "plutil", "10.13"
    assert_floor false, "names macOS 10.13, not 15.0"
  end

  test "a name with an accent is read in a shell without UTF-8" do
    File.rename "#{@dir}/app/linux", "#{@dir}/app/progrämme"
    says "objdump", "progrämme:\n    0x0d696914 0x00 11 GLIBC_2.43\n"
    assert_floor false, "needs GLIBC 2.43", locale: "C"
  end

  test "a file that cannot be read, or none at all, is no pass" do
    says "objdump", "", status: 1
    assert_floor false, "Cannot inspect"
    File.delete "#{@dir}/app/linux"
    assert_floor false, "No native files found"
  end

  private
    def says(program, output, status: 0)
      File.write "#{@dir}/#{program}.txt", output
      File.write "#{@dir}/bin/#{program}", "#!/bin/sh\ncat '#{@dir}/#{program}.txt'\nexit #{status}\n", perm: 0o755
    end

    def needs(*versions)
      says "objdump", versions.map { "    0x0d696914 0x00 11 #{it}\n" }.join
    end

    def mac_file
      File.delete "#{@dir}/app/linux"
      File.binwrite "#{@dir}/app/mac", [ "cffaedfe" ].pack("H*")
    end

    def assert_floor(passes, says, locale: nil)
      env = { "PATH" => "#{@dir}/bin:#{ENV["PATH"]}" }
      env["LC_ALL"] = locale if locale
      output, status = Open3.capture2e(env, RbConfig.ruby, "scripts/desktop-floor.rb", "#{@dir}/app")
      assert_equal passes, status.success?, output
      assert_includes output, says
    end
end
