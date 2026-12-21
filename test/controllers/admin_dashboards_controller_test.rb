require "test_helper"
require "rubygems/package"
require "zlib"

class AdminDashboardsControllerTest < ActionDispatch::IntegrationTest
  test "unauthenticated visitor is redirected to sign-in" do
    get admin_path
    assert_redirected_to new_session_path
  end

  test "non-owner gets 403 on every admin route" do
    sign_in_as members(:person)

    get admin_path
    assert_response :forbidden

    post admin_search_rebuild_path
    assert_response :forbidden

    post admin_backup_path
    assert_response :forbidden

    get admin_import_path
    assert_response :forbidden

    post admin_import_path
    assert_response :forbidden
  end

  test "owner views ops dashboard without exposing SMTP password" do
    sign_in_as members(:owner)

    old_host = ENV["CAIRN_SMTP_HOST"]
    old_pass = ENV["CAIRN_SMTP_PASSWORD"]
    ENV["CAIRN_SMTP_HOST"] = "smtp.example.test"
    ENV["CAIRN_SMTP_PASSWORD"] = "super-secret-smtp-password"

    get admin_path
    assert_response :success
    assert_match Cairn::VERSION, response.body
    assert_match "smtp.example.test", response.body
    assert_no_match(/super-secret-smtp-password/, response.body)
    assert_match "Search index (FTS5)", response.body
    assert_match "Background jobs", response.body
    assert_match "Connectors", response.body
  ensure
    ENV["CAIRN_SMTP_HOST"] = old_host
    ENV["CAIRN_SMTP_PASSWORD"] = old_pass
  end

  test "owner can rebuild the FTS5 search index" do
    sign_in_as members(:owner)

    post admin_search_rebuild_path
    assert_redirected_to admin_path
    assert_match(/Rebuilt search index/, flash[:notice])
  end

  test "owner can download a fresh tar.gz backup" do
    sign_in_as members(:owner)

    post admin_backup_path
    assert_response :success
    assert_equal "application/gzip", response.media_type
    assert_match(/attachment; filename="cairn-backup-.*\.tar\.gz"/, response.headers["Content-Disposition"])

    entries = []
    Zlib::GzipReader.wrap(StringIO.new(response.body)) do |gz|
      Gem::Package::TarReader.new(gz) do |tar|
        tar.each { |entry| entries << entry.full_name }
      end
    end
    assert_includes entries, Cairn::Backup::MANIFEST
    assert_includes entries, Cairn::Backup::DATABASE
  end

  test "owner can upload a Basecamp JSON export on /admin/import" do
    sign_in_as members(:owner)

    get admin_import_path
    assert_response :success

    Dir.mktmpdir do |dir|
      path = File.join(dir, "basecamp.json")
      File.write(path, JSON.generate(name: "UI Imported Project", messages: [ { subject: "Hello", content: "<p>Hi</p>" } ]))
      upload = Rack::Test::UploadedFile.new(path, "application/json")

      assert_difference -> { Project.count }, 1 do
        post admin_import_path, params: { file: upload }
      end
      project = Project.find_by!(name: "UI Imported Project")
      assert_redirected_to project_path(project)
      assert_match(/Created project "UI Imported Project"/, flash[:notice])
    end
  end

  test "the backup is streamed while writing, and nothing of it is left behind" do
    sign_in_as members(:owner)
    Dir.mktmpdir do |data|
      with_env("CAIRN_DATA" => data) do
        original_binread = File.method(:binread)
        File.define_singleton_method(:binread) do |path, *args|
          raise "read the whole backup into memory" if path.to_s.end_with?(".tar.gz")
          original_binread.call(path, *args)
        end
        post admin_backup_path
      ensure
        File.define_singleton_method(:binread, original_binread)
      end
      assert_response :success
      assert_not response.body.empty?
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_equal "no", response.headers["X-Accel-Buffering"]
      assert_equal "application/gzip", response.media_type
      assert_match(/\Aattachment; filename="cairn-backup-.*\.tar\.gz"/, response.headers["Content-Disposition"])
      assert_empty Dir.children(data)
    end
  end

  test "a backup's body is emitted in fixed chunks, never held whole" do
    chunks = []
    yielder = Object.new
    yielder.define_singleton_method(:<<) { |chunk| chunks << chunk }

    writer = Cairn::Backup::ChunkWriter.new(yielder, 16)
    writer.write("a" * 37)
    assert_equal [ 16, 16 ], chunks.map(&:bytesize)
    writer.flush
    assert_equal [ 16, 16, 5 ], chunks.map(&:bytesize)
    assert_equal "a" * 37, chunks.join
  end

  test "a backup that fails says so" do
    sign_in_as members(:owner)
    original = Cairn::Backup.method(:open_stream)
    Cairn::Backup.define_singleton_method(:open_stream) { |**| raise Cairn::Backup::Failed, "the disk is full" }
    post admin_backup_path
    assert_redirected_to admin_path
    assert_equal "Backup failed: the disk is full", flash[:alert]
  ensure
    Cairn::Backup.define_singleton_method(:open_stream, original) if original
  end

  test "admin dashboard shows when the last nightly backup ran and its size" do
    sign_in_as members(:owner)
    Dir.mktmpdir do |data|
      with_env("CAIRN_DATA" => data) do
        get admin_path
        assert_response :success
        assert_match "Last nightly backup", response.body
        assert_match "Not run yet", response.body

        Cairn::Backup.write_nightly(now: Time.utc(2026, 12, 21, 3, 17, 0))

        get admin_path
        assert_response :success
        assert_no_match "Not run yet", response.body
        assert_match "1 backup (keeps last 14)", response.body
      end
    end
  end
end
