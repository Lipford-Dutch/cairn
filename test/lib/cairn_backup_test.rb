require "rubygems/package"
require "test_helper"
require "open3"

# bin/cairn backup and restore (M12). The round trip runs in a subprocess with
# its own data folder (see test/test_helpers/backup_probe.rb); the refusals
# that come before anything is touched run here.
class CairnBackupTest < ActiveSupport::TestCase
  PROBE = Rails.root.join("test/test_helpers/backup_probe.rb").to_s

  setup do
    @dir = Dir.mktmpdir("cairn-backup-test")
    # For the restores run here: not where a server may be running.
    @data, ENV["CAIRN_DATA"] = ENV["CAIRN_DATA"], File.join(@dir, "here")
  end

  teardown do
    ENV["CAIRN_DATA"] = @data
    FileUtils.chmod_R("u+rwX", @dir)
    FileUtils.rm_rf(@dir)
  end

  def rails(*args, data:, env: "test")
    Open3.capture3(settings(data, env), RbConfig.ruby, Rails.root.join("bin/rails").to_s, *args,
      chdir: Rails.root.to_s)
  end

  def settings(data, env)
    { "RAILS_ENV" => env, "CAIRN_DATA" => data, "SECRET_KEY_BASE" => "x" * 64, "CAIRN_URL" => "https://cairn.example.org" }
  end

  def tarball(path, entries)
    File.open(path, "wb") do |file|
      gzip = Zlib::GzipWriter.new(file)
      Gem::Package::TarWriter.new(gzip) do |tar|
        entries.each { |name, text| tar.add_file_simple(name, 0o644, text.bytesize) { |io| io.write(text) } }
      end
      gzip.close
    end
    path
  end

  test "back up while writing, change data, restore, and find the earlier data and its file" do
    data = File.join(@dir, "data")
    _, err, status = rails("db:prepare", data: data)
    assert status.success?, err
    out, err, status = rails("runner", PROBE, File.join(@dir, "backup.tar.gz"), data: data)
    assert status.success?, err
    seen = JSON.parse(out.lines.last)

    assert_equal 1, seen["counts"]["files"]
    assert_match(/already has data; add --replace/, seen["refused"])
    assert_equal "Changed after the backup", seen["title_after_refusal"], "a refused restore changes nothing"
    assert_match(%r{/safety/before-restore-\d{8}-\d{6}\.tar\.gz\z}, seen["safety_copy"])
    assert seen["safety_copy_size"].positive?

    assert_equal "Before the backup", seen["title"]
    assert_equal 0, seen["added_after"]
    assert_includes 0..40, seen["written_during"]
    assert seen["file"], "the stored file came back"
    assert seen["file_on_card"], "and is still on the card's comment"
    assert_equal "before", seen["keys"], "the push keys came back"
    assert_equal "ok", seen["integrity"]
    assert_equal [ "Before the backup" ], seen["search"], "the search index came back with the records"

    assert_equal({ "connections" => 1, "webhooks" => 1 }, seen["paused"])
    assert_equal "paused", seen["link_after_restore"]["status"], "a restored copy cannot post as the live install"
    assert_equal "restore", seen["link_after_restore"]["status_reason"]
    assert seen["link_after_restore"]["paused_at"].present?
    assert_equal false, seen["webhook_after_restore"], "and its webhooks are paused too"
    assert seen["webhook_paused_by_restore"], "saying a restore paused them"
    assert_equal [ true, true ], seen["listed_after_restore"], "both are listed to resume from /admin"
    assert_nil seen["kept_paused"]
    assert_equal "active", seen["link_after_keep"], "--keep-connections leaves them as they were"
  end

  test "a backup from bin/cairn backup is a gzipped tar of the manifest, database and files" do
    data = File.join(@dir, "data")
    rails("db:prepare", data: data)
    out = File.join(@dir, "b.tar.gz")
    _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "backup", out)
    assert status.success?, err
    assert_match(/Backed up the database and 0 files/, err)
    names = Gem::Package::TarReader.new(Zlib::GzipReader.open(out)).map(&:full_name)
    assert_equal [ "cairn-backup.json", "database.sqlite3" ], names
    assert_equal "100600", format("%o", File.stat(out).mode)

    _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "backup", out)
    assert_equal 1, status.exitstatus
    assert_match(/already exists/, err)
  end

  test "a missing or damaged database, or no folder to write in, is a sentence, not a traceback" do
    # The last line of stderr (a system library may warn above it), and no traceback.
    cairn = lambda do |data, out|
      _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "backup", out)
      assert_no_match(/\.rb:\d+:in /, err)
      [ nil, err.lines.last, status ]
    end
    empty = File.join(@dir, "empty").tap { |dir| FileUtils.mkdir_p(dir) }
    _, err, status = cairn.(empty, File.join(@dir, "a.tar.gz"))
    assert_equal [ 1, "cairn: there is no database at #{empty}/test.sqlite3; is CAIRN_DATA set to this install's data folder?\n" ],
      [ status.exitstatus, err ]

    damaged = File.join(@dir, "damaged").tap { |dir| FileUtils.mkdir_p(dir) }
    File.write(File.join(damaged, "test.sqlite3"), "not a sqlite db" * 100)
    _, err, status = cairn.(damaged, File.join(@dir, "b.tar.gz"))
    assert_equal [ 1, "cairn: the database at #{damaged}/test.sqlite3 cannot be read: file is not a database\n" ], [ status.exitstatus, err ]

    data = File.join(@dir, "data")
    rails("db:prepare", data: data)
    _, err, status = cairn.(data, File.join(@dir, "no-such-dir", "c.tar.gz"))
    assert_equal [ 1, "cairn: there is no folder #{@dir}/no-such-dir to write c.tar.gz in\n" ], [ status.exitstatus, err ]
    assert_not File.exist?(File.join(@dir, "a.tar.gz")) || File.exist?(File.join(@dir, "b.tar.gz"))
  end

  test "a backup made before the rename, with a pmb-backup.json manifest, still restores" do
    old = File.join(@dir, "old")
    _, err, status = rails("db:prepare", data: old)
    assert status.success?, err
    made = File.join(@dir, "made.tar.gz")
    _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => old }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "backup", made)
    assert status.success?, err
    entries = Gem::Package::TarReader.new(Zlib::GzipReader.open(made)).to_h { |entry| [ entry.full_name, entry.read ] }
    manifest = JSON.parse(entries.delete("cairn-backup.json")).transform_keys { |key| key == "cairn_version" ? "pmb_version" : key }
    legacy = tarball(File.join(@dir, "legacy.tar.gz"), { "pmb-backup.json" => JSON.generate(manifest) }.merge(entries))

    fresh = File.join(@dir, "fresh")
    _, err, status = rails("db:prepare", data: fresh)
    assert status.success?, err
    _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => fresh }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "restore", legacy)
    assert status.success?, err
    assert_match(/Restored the backup made .* by Cairn #{Regexp.escape(Cairn::VERSION)}/, err)
  end

  test "restoring a backup with no push keys leaves none; the safety copy keeps the old ones" do
    cairn = ->(data, *args) { Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, *args) }
    without_keys, with_keys = File.join(@dir, "without"), File.join(@dir, "with")
    [ without_keys, with_keys ].each { |data| assert rails("db:prepare", data: data)[2].success? }
    backup = File.join(@dir, "no-keys.tar.gz")
    _, err, status = cairn.(without_keys, "backup", backup)
    assert status.success?, err
    File.write(File.join(with_keys, "vapid.json"), JSON.generate(public_key: "old", private_key: "old"))
    _, err, status = rails("runner", %(Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")), data: with_keys)
    assert status.success?, err

    _, err, status = cairn.(with_keys, "restore", backup, "--replace")
    assert status.success?, err
    assert_not File.exist?(File.join(with_keys, "vapid.json")), "the old keys are not the restored install's"
    safety = Dir[File.join(with_keys, "safety", "*.tar.gz")].sole
    assert_includes Gem::Package::TarReader.new(Zlib::GzipReader.open(safety)).map(&:full_name), "vapid.json"
  end

  test "a file that is not a backup is refused" do
    path = File.join(@dir, "junk.tar.gz")
    File.write(path, "not a backup")
    assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(path) }
    assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(File.join(@dir, "missing.tar.gz")) }
    assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(tarball(File.join(@dir, "empty.tar.gz"), "readme.txt" => "hi")) }
  end

  test "a backup with a path out of its folder is refused before anything is written" do
    %w[ ../escape files/../../escape /etc/escape files/./x ].each do |name|
      path = tarball(File.join(@dir, "evil.tar.gz"), name => "x")
      error = assert_raises(Cairn::Restore::Refused, name) { Cairn::Restore.run(path) }
      assert_match(/unsafe path/, error.message)
      assert_not File.exist?(File.join(@dir, "escape"))
    end
  end

  test "a backup of another format is refused" do
    path = tarball(File.join(@dir, "future.tar.gz"), "cairn-backup.json" => '{"format":99}', "database.sqlite3" => "")
    assert_match(/format 99/, assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(path) }.message)
  end

  test "a backup that unpacks larger than the room left is refused before it is written out" do
    path = tarball(File.join(@dir, "big.tar.gz"), "cairn-backup.json" => %({"format":1}), "database.sqlite3" => "x" * 5_000)
    restore = Cairn::Restore.new(path, replace: false, now: Time.now.utc)
    restore.define_singleton_method(:ceiling) { |_dir| 1_000 }
    error = assert_raises(Cairn::Restore::Refused) { restore.run }
    assert_equal "the backup unpacks to more than there is room for in #{Cairn::Data.root}", error.message
  end

  test "the room left is the data folder's free space, less a reserve" do
    restore = Cairn::Restore.new("unused", replace: false, now: Time.now.utc)
    room = restore.send(:ceiling, @dir)
    assert_operator room, :>, 0
    assert_not_equal Cairn::Restore::FALLBACK_CEILING, room, "read from df"
  end

  test "a manifest that is not a JSON object is refused with a sentence" do
    [ "[1,2]", "1", %("format"), "null" ].each do |manifest|
      path = tarball(File.join(@dir, "odd.tar.gz"), "cairn-backup.json" => manifest, "database.sqlite3" => "")
      error = assert_raises(Cairn::Restore::Refused, manifest) { Cairn::Restore.run(path) }
      assert_equal "that is not a Cairn backup (its manifest is not a JSON object)", error.message
    end
  end

  test "another program's sound SQLite database is refused" do
    other = File.join(@dir, "other.sqlite3")
    SQLite3::Database.new(other) { |db| db.execute("CREATE TABLE other_app_table (id INTEGER PRIMARY KEY, secret TEXT)") }
    path = tarball(File.join(@dir, "other.tar.gz"), "cairn-backup.json" => %({"format":#{Cairn::Backup::FORMAT}}),
      "database.sqlite3" => File.binread(other))
    # Without --replace: had the check passed, the test's own database is not replaced.
    error = assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(path) }
    assert_equal "the backup's database is not Cairn's (it has no schema_migrations, members, projects, memberships table)", error.message
  end

  test "a database never set up, one from a newer Cairn, or files that is no folder is refused with a sentence" do
    backup = lambda do |versions, extra = {}|
      path = File.join(@dir, "db-#{SecureRandom.hex(4)}.sqlite3")
      SQLite3::Database.new(path) do |db|
        %w[ members projects memberships ].each { |table| db.execute("CREATE TABLE #{table} (id INTEGER PRIMARY KEY)") }
        db.execute("CREATE TABLE schema_migrations (version TEXT PRIMARY KEY)")
        versions.each { |version| db.execute("INSERT INTO schema_migrations VALUES (?)", [ version ]) }
      end
      tarball(File.join(@dir, "odd.tar.gz"), { "cairn-backup.json" => %({"format":#{Cairn::Backup::FORMAT}}), "database.sqlite3" => File.binread(path) }.merge(extra))
    end
    message = ->(path) { assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(path) }.message }

    assert_match(/never set up/, message.(backup.([])))
    assert_match(/made by a newer Cairn than this one/, message.(backup.([ "20200101000000", "29990101000000" ])))
    assert_match(/its files is not a folder/, message.(backup.([ "20200101000000" ], "files" => "hello")))
  end

  test "restoring a backup from before the column says which webhooks it paused, and Cairn still updates it" do
    env = ->(data) { { "RAILS_ENV" => "test", "CAIRN_DATA" => data } }
    cairn = ->(data, *args) { Open3.capture3(env.(data), RbConfig.ruby, Rails.root.join("bin/cairn").to_s, *args) }
    old, fresh = File.join(@dir, "old"), File.join(@dir, "fresh")
    [ old, fresh ].each { |data| assert rails("db:prepare", data: data)[2].success? }
    _, err, status = rails("runner", <<~RUBY, data: old)
      owner = Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
      project = Project.start(by: owner, name: "Old")
      Webhook.add(project: project, by: owner, url: "https://hooks.example.com/cairn", events: [ "card.created" ])
    RUBY
    assert status.success?, err
    made = File.join(@dir, "made.tar.gz")
    assert cairn.(old, "backup", made)[2].success?

    entries = Gem::Package::TarReader.new(Zlib::GzipReader.open(made)).to_h { |entry| [ entry.full_name, entry.read ] }
    path = File.join(@dir, "older.sqlite3")
    File.binwrite(path, entries["database.sqlite3"])
    SQLite3::Database.new(path) do |db|
      db.execute("ALTER TABLE webhooks DROP COLUMN paused_by_restore_at")
      db.execute("ALTER TABLE link_external_links DROP COLUMN pending")
      db.execute("ALTER TABLE events DROP COLUMN link_connection_id")
      db.execute("DELETE FROM schema_migrations WHERE version = '20261221184809'")
    end
    older = tarball(File.join(@dir, "older.tar.gz"), entries.merge("database.sqlite3" => File.binread(path)))

    _, err, status = cairn.(fresh, "restore", older)
    assert status.success?, err
    # Not db:prepare, which would also write db/schema.rb from this database.
    out, err, status = rails("runner", "ActiveRecord::Base.connection_pool.migration_context.migrate; puts [ Webhook.active.count, Link::RestorePauses.webhooks.count, ActiveRecord::Base.connection.column_exists?(:events, :link_connection_id) ].inspect", data: fresh)
    assert status.success?, err
    assert_equal "[0, 1, true]", out.lines.last.strip
  end

  test "a restore pauses the active connected apps and webhooks and no others, even when it fails once the database is in place" do
    data, backup = File.join(@dir, "partway"), File.join(@dir, "partway.tar.gz")
    assert rails("db:prepare", data: data)[2].success?
    out, err, status = rails("runner", <<~RUBY, data: data)
      owner = Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
      project = Project.start(by: owner, name: "Partway")
      Webhook.add(project: project, by: owner, url: "https://hooks.example.com/cairn", events: [ "card.created" ])
      connect = ->(peer, **rest) do
        Link::Connection.create!(role: "issuer", created_by: owner, local_origin: "https://cairn.example.com", peer_app: "rapport",
          peer_version: "0.3.0", peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J0\#{peer}", peer_origin: "https://crm\#{peer.downcase}.example.com",
          incoming_token_digest: Link::Credentials.digest(Link::Credentials.new_token), **rest)
      end
      connect.("K")
      connect.("M", status: "paused", status_reason: "owner", paused_at: Time.current)
      connect.("N", status: "paused", status_reason: "delivery_failures", paused_at: Time.current)
      connect.("P", status: "revoked", status_reason: "owner", revoked_at: Time.current)
      states = -> { Link::Connection.order(:id).pluck(:status, :status_reason).map { |state| state.compact.join(" ") } }
      Cairn::Backup.write(#{backup.inspect})
      swap = Cairn::RestoreInstall.instance_method(:place_files)
      fails = ->(**options) do
        Cairn::RestoreInstall.define_method(:place_files) { raise Errno::EACCES, "files" }
        Cairn::Restore.run(#{backup.inspect}, replace: true, **options)
      rescue Cairn::RestoreInstall::Unfinished
        [ states.call, Webhook.active.count, Link::RestorePauses.webhooks.count ]
      ensure
        Cairn::RestoreInstall.define_method(:place_files, swap)
      end
      puts fails.(now: Time.now.utc + 1).to_json
      puts fails.(now: Time.now.utc + 2, keep_connections: true).to_json
      puts Cairn::Restore.run(#{backup.inspect}, replace: true, now: Time.now.utc + 3)[:paused].to_json
      puts states.call.to_json
      # What Resume all on /admin would resume: only what the restore paused.
      listed = Link::RestorePauses.connections.sole
      puts listed == Link::Connection.order(:id).first && listed.paused_at.between?(1.minute.ago, 1.minute.from_now)
    RUBY
    assert status.success?, err
    kept = [ "paused owner", "paused delivery_failures", "revoked owner" ]
    partway, left_on, counts, whole, listed = out.lines.last(5).map { |line| JSON.parse(line) }
    assert_equal [ [ "paused restore", *kept ], 0, 1 ], partway
    assert_equal [ [ "active", *kept ], 1, 0 ], left_on, "--keep-connections leaves them on"
    assert_equal({ "connections" => 1, "webhooks" => 1 }, counts)
    assert_equal [ "paused restore", *kept ], whole, "one paused on purpose, or revoked, keeps its state and reason"
    assert listed
  end

  test "a session that is only a number is ended even when the restore fails once the database is in place" do
    data, backup = File.join(@dir, "ended"), File.join(@dir, "ended.tar.gz")
    assert rails("db:prepare", data: data)[2].success?
    out, err, status = rails("runner", <<~RUBY, data: data)
      owner = Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
      kept, numbered = 2.times.map { owner.sessions.create! }
      numbered.update_column(:token, nil)
      [ kept, numbered ].each { |s| s.push_subscriptions.new(member: owner, endpoint: "https://push.example.com/\#{s.id}", p256dh: "x", auth: "x", device_name: "d").save!(validate: false) }
      Cairn::Backup.write(#{backup.inspect})
      # The files' swap failing, and then the step after it.
      %i[ place_files install_keys ].each_with_index do |step, index|
        [ false, true ].each do |keep|
          Cairn::RestoreInstall.class_eval { alias_method(:working, step); define_method(step) { raise Errno::EACCES, step.to_s } }
          Cairn::Restore.run(#{backup.inspect}, replace: true, keep_connections: keep, now: Time.now.utc + index * 2 + (keep ? 1 : 0))
        rescue Cairn::RestoreInstall::Unfinished
          puts [ step, Session.ids == [ kept.id ], PushSubscription.pluck(:session_id) == [ kept.id ] ].inspect
        ensure
          Cairn::RestoreInstall.alias_method(step, :working)
        end
      end
    RUBY
    assert status.success?, err
    assert_equal [ "[:place_files, true, true]" ] * 2 + [ "[:install_keys, true, true]" ] * 2, out.lines.last(4).map(&:strip)
  end

  test "a restore ends the sessions that are only a number, and keeps those with a token" do
    data, backup = File.join(@dir, "sessions"), File.join(@dir, "sessions.tar.gz")
    assert rails("db:prepare", data: data)[2].success?
    out, err, status = rails("runner", <<~RUBY, data: data)
      owner = Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
      kept, numbered = 2.times.map { owner.sessions.create! }
      numbered.update_column(:token, nil)
      [ kept, numbered ].each { |s| s.push_subscriptions.new(member: owner, endpoint: "https://push.example.com/\#{s.id}", p256dh: "x", auth: "x", device_name: "d").save!(validate: false) }
      Cairn::Backup.write(#{backup.inspect})
      Cairn::Restore.run(#{backup.inspect}, replace: true)
      puts [ Session.ids == [ kept.id ], PushSubscription.pluck(:session_id) == [ kept.id ] ].inspect
      ActiveRecord::Base.connection.remove_index(:sessions, :token)
      ActiveRecord::Base.connection.remove_column(:sessions, :token)
      Cairn::Backup.write(#{(backup + ".2").inspect})
      Cairn::Restore.run(#{(backup + ".2").inspect}, replace: true, now: Time.now.utc + 1)
      puts ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM sessions")
    RUBY
    assert status.success?, err
    assert_equal [ "[true, true]", "0" ], out.lines.last(2).map(&:strip)
  end

  # Pat's stand-in for the feeds: an owner, a column to add cards to, a
  # connected app and the ways to read both feeds, in a fresh process.
  FEEDS = <<~RUBY
    owner = Member.find_by(email_address: "here@example.org") || Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
    unless Column.exists?
      Board.start(project: Project.start(by: owner, name: "Events"), by: owner, name: "Board")
      Link::Connection.create!(role: "issuer", created_by: owner, local_origin: "https://cairn.example.com", peer_app: "rapport",
        peer_version: "0.3.0", peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K", peer_origin: "https://crm.example.com",
        incoming_token_digest: Link::Credentials.digest(Link::Credentials.new_token))
    end
    happen = ->(name) do
      Column.first.add_card(by: Member.find(owner.id), title: name)
      Link::Connection.first.events.create!(event_id: "evt_\#{name}", event_type: "project.archived", body: { id: name }.to_json, occurred_at: Time.current)
      [ Event.maximum(:id), Link::Event.maximum(:id) ]
    end
    feed = ->(**query) { Cairn::AgentApi.new(Member.find(owner.id), base_url: "https://cairn.example.com").list_events(**query) }
    titles = ->(page) { page[:data].map { |event| event.dig(:item, :title) } }
    linked = ->(after) { Link::Feed.new(Link::Connection.first).page(after: after)[:events].map { |event| event["id"] } rescue $!.message[/older than/] }
  RUBY

  # The last lines a script run in this data folder printed.
  def feeds(data, script, last:)
    assert rails("db:prepare", data: data)[2].success?
    out, err, status = rails("runner", FEEDS + script, data: data)
    assert status.success?, err
    out.lines.last(last).map(&:strip)
  end

  test "event ids used before a restore are not used again after it, so a feed cursor misses nothing" do
    lines = feeds(File.join(@dir, "events"), <<~RUBY, last: 3)
      backup = #{File.join(@dir, "events.tar.gz").inspect}
      happen.("before")
      Cairn::Backup.write(backup)
      used = 3.times.map { |i| happen.("lost_\#{i}") }.last
      Cairn::Restore.run(backup, replace: true)
      after = happen.("after")
      puts after.zip(used).all? { |now, before| now > before }
      puts titles.(feed.(after: used.first)).inspect
      puts linked.("e\#{used.last}").inspect
    RUBY
    assert_equal [ "true", %(["after"]), %("older than") ], lines
  end

  test "a restore that fails once the database is in place does not give the ids out again" do
    lines = feeds(File.join(@dir, "failed"), <<~RUBY, last: 2)
      backup = #{File.join(@dir, "failed.tar.gz").inspect}
      happen.("before")
      Cairn::Backup.write(backup)
      used = 3.times.map { |i| happen.("lost_\#{i}") }.last
      Cairn::RestoreInstall.define_method(:place_files) { raise Errno::EACCES, "files" }
      begin
        Cairn::Restore.run(backup, replace: true)
      rescue Cairn::RestoreInstall::Unfinished
        puts "failed"
      end
      puts happen.("after").zip(used).all? { |now, before| now > before }
    RUBY
    assert_equal %w[ failed true ], lines
  end

  test "each empty machine a backup is restored on gives out ids of its own, past those of the machine it came from" do
    backup = File.join(@dir, "moved.tar.gz")
    old = feeds(File.join(@dir, "old"), <<~RUBY, last: 1).first.split.map(&:to_i)
      happen.("before")
      Cairn::Backup.write(#{backup.inspect})
      puts 3.times.map { |i| happen.("lost_\#{i}") }.last.join(" ")
    RUBY
    first, second = %w[ first second ].map do |name|
      ids, read, linked = feeds(File.join(@dir, name), <<~RUBY, last: 3)
        Cairn::Restore.run(#{backup.inspect}, replace: true)
        # Polled only after ids would have passed the old cursor.
        ids = %w[ a b c d e ].map { |title| happen.(title) }
        puts ids.first.join(" ")
        puts titles.(feed.(after: #{old.first})).inspect
        puts linked.("e#{old.last}").inspect
      RUBY
      assert_equal %(["a", "b", "c", "d", "e"]), read
      assert_equal %("older than"), linked, "the peer is told to read afresh, not given a wrong place"
      ids.split.map(&:to_i)
    end
    first.zip(second, old).each { |one, two, before| assert_operator two, :>, one; assert_operator one, :>, before }
  end

  test "a backup restores into an empty data folder, and its feeds go on past the ids it came with" do
    backup, empty = File.join(@dir, "first.tar.gz"), File.join(@dir, "empty")
    old = feeds(File.join(@dir, "source"), <<~RUBY, last: 1).first.split.map(&:to_i)
      ids = happen.("before")
      Cairn::Backup.write(#{backup.inspect})
      puts ids.join(" ")
    RUBY
    FileUtils.mkdir_p(empty)
    _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => empty }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "restore", backup)
    assert status.success?, err
    assert_match(/Restored the backup made/, err)

    ids, read = feeds(empty, <<~RUBY, last: 2)
      puts happen.("after").join(" ")
      puts titles.(feed.(after: #{old.first})).inspect
    RUBY
    ids.split.map(&:to_i).zip(old).each { |now, before| assert_operator now, :>, before }
    assert_equal %(["after"]), read
  end

  test "restoring an older backup and then the safety copy does not replay events already read" do
    lines = feeds(File.join(@dir, "round"), <<~RUBY, last: 3)
      backup = #{File.join(@dir, "round.tar.gz").inspect}
      happen.("before")
      Cairn::Backup.write(backup)
      3.times { |i| happen.("later_\#{i}") }
      cursor = feed.()[:next_cursor]
      safety = Cairn::Restore.run(backup, replace: true)[:safety_copy]
      page = feed.(after: cursor.to_i)
      puts page == { data: [], next_cursor: cursor }
      Cairn::Restore.run(safety, replace: true, now: Time.now.utc + 60)
      puts titles.(page = feed.(after: page[:next_cursor].to_i)).inspect
      happen.("new")
      puts titles.(feed.(after: page[:next_cursor].to_i)).inspect
    RUBY
    assert_equal [ "true", "[]", %(["new"]) ], lines
  end

  # What each of the three holds as Cairn starts, and what a restore left.
  STATE = <<~RUBY
    file = Dir.glob(File.join(Cairn::Backup.files_root, "**/*")).select { |path| File.file?(path) }.map { |path| File.read(path) }
    keys = File.exist?(Cairn::Backup.keys_path) ? File.read(Cairn::Backup.keys_path) : nil
    puts [ Project.pluck(:name), file, keys, Dir.children(Cairn::RestoreInstall.folder) - [ "lock" ] ].to_json
  RUBY

  KILL = 'Process.kill("KILL", Process.pid); sleep'

  def cairn(*args, data:, env: "test")
    Open3.capture3(settings(data, env), RbConfig.ruby, Rails.root.join("bin/cairn").to_s, *args)
  end

  # A data folder whose database, files and keys all say name, and a backup of
  # it beside it.
  def marked(name, keys: true, data: File.join(@dir, name), env: "test")
    _, err, status = rails("db:prepare", data: data, env: env)
    assert status.success?, err
    _, err, status = rails("runner", <<~RUBY, data: data, env: env)
      owner = Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
      Project.start(by: owner, name: #{name.inspect})
      path = File.join(Cairn::Backup.files_root, "ab/cd/one")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, #{name.inspect})
      #{"File.write(Cairn::Backup.keys_path, #{name.inspect})" if keys}
      Cairn::Backup.write(#{backup_of(name).inspect})
    RUBY
    assert status.success?, err
    data
  end

  def backup_of(name)
    File.join(@dir, "#{name}.tar.gz")
  end

  # A copy of the data folder where restoring the backup of name was killed as
  # it came to step.
  def killed(data, name, step, env: "test")
    copy = File.join(@dir, "killed-#{SecureRandom.hex(4)}").tap { |path| FileUtils.cp_r(data, path) }
    _, err, status = rails("runner", <<~RUBY, data: copy, env: env)
      Cairn::RestoreInstall.define_method(#{step.to_sym.inspect}) { #{KILL} }
      Cairn::Restore.run(#{backup_of(name).inspect}, replace: true)
    RUBY
    assert_equal Signal.list["KILL"], status.termsig, "#{step}: #{err}"
    copy
  end

  def state(data, env: "test")
    out, err, status = rails("runner", STATE, data: data, env: env)
    assert status.success?, err
    [ JSON.parse(out.lines.last), err ]
  end

  def whole(name, keys: true)
    [ [ name ], [ name ], (name if keys), [] ]
  end

  test "a restore killed at any point is finished whole when Cairn next starts" do
    old = marked("old")
    marked("new")
    marked("keyless", keys: false)
    %w[ install_database set_aside_files place_files install_keys close ].each do |step|
      found, err = state(killed(old, "new", step))
      assert_equal whole("new"), found, step
      assert_match(/finished a restore that had stopped partway/, err)
    end
    assert_equal whole("keyless", keys: false), state(killed(old, "keyless", "close")).first

    # Killed again while the next start was finishing it.
    data = killed(old, "new", "place_files")
    again = File.join(@dir, "again.rb")
    File.write(again, <<~RUBY)
      require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}
      Cairn::RestoreInstall.define_method(:install_keys) { #{KILL} }
      Cairn::RestoreInstall.enter
    RUBY
    assert_equal Signal.list["KILL"], Open3.capture3({ "CAIRN_DATA" => data }, RbConfig.ruby, again)[2].termsig
    assert_equal whole("new"), state(data).first

    # Before it was ready, nothing has changed.
    _, _, status = rails("runner", <<~RUBY, data: old)
      Cairn::Disk.define_singleton_method(:sync_tree) { |*| #{KILL} }
      Cairn::Restore.run(#{backup_of("new").inspect}, replace: true)
    RUBY
    assert_equal Signal.list["KILL"], status.termsig
    assert_equal [ [ "old" ], [ "old" ], "old", [ "staging" ] ], state(old).first
  end

  test "a restore stopped with Ctrl-C partway is finished when Cairn next starts" do
    data = marked("was")
    marked("is")
    _, _, status = rails("runner", <<~RUBY, data: data)
      Cairn::RestoreInstall.define_method(:place_files) { raise Interrupt }
      Cairn::Restore.run(#{backup_of("is").inspect}, replace: true)
    RUBY
    assert_not status.success?
    assert_equal whole("is"), state(data).first
  end

  test "Cairn does not start on a restore it is not sure of, keeps it, and a restore with --replace takes its place" do
    skip "root can read everything" if Process.uid.zero?

    old = marked("old")
    marked("new")
    before = killed(old, "new", "install_database")
    between = killed(old, "new", "place_files")
    plan = ->(change) { ->(dir) { File.write("#{dir}/install.json", change.(JSON.parse(File.read("#{dir}/install.json")))) } }
    faults = {
      "scratch unreadable" => [ between, ->(dir) { File.chmod(0, dir) } ],
      "all unreadable" => [ between, ->(dir) { File.chmod(0, File.dirname(dir)) } ],
      "files unreadable" => [ between, ->(dir) { File.chmod(0, "#{dir}/files/ab") } ],
      "database gone" => [ before, ->(dir) { File.delete("#{dir}/database.sqlite3") } ],
      "database damaged" => [ before, ->(dir) { File.write("#{dir}/database.sqlite3", "x", 100) } ],
      "files gone" => [ before, ->(dir) { FileUtils.rm_r("#{dir}/files") } ],
      "one file gone" => [ between, ->(dir) { File.delete("#{dir}/files/ab/cd/one") } ],
      "keys gone" => [ before, ->(dir) { File.delete("#{dir}/vapid.json") } ],
      "plan gone" => [ before, ->(dir) { File.delete("#{dir}/install.json") } ],
      "plan cut short" => [ before, ->(dir) { File.truncate("#{dir}/install.json", 20) } ],
      "plan a list" => [ before, plan.(->(_) { "[]" }) ],
      "plan null" => [ before, plan.(->(_) { "null" }) ],
      "plan with a list in it" => [ before, plan.(->(was) { was.merge("files" => []).to_json }) ],
      "plan with more in it" => [ before, plan.(->(was) { was.merge("to" => "/").to_json }) ],
      "plan for another environment" => [ before, plan.(->(was) { was.merge("env" => "production").to_json }) ],
      "plan for a path" => [ before, plan.(->(was) { was.merge("env" => "../../x").to_json }) ],
      "another format" => [ before, plan.(->(was) { was.merge("format" => 2).to_json }) ],
      "a newer Cairn's" => [ before, plan.(->(was) { was.merge("schema" => "29990101000000").to_json }) ]
    }
    faults.each do |name, (from, spoil)|
      data = File.join(@dir, name.tr(" '", "--")).tap { |path| FileUtils.cp_r(from, path, preserve: true) }
      ready = Dir.glob(File.join(data, ".cairn-restore/pending-*")).sole
      spoil.(ready)
      out = File.join(@dir, "mixed.tar.gz")
      _, err, status = cairn("backup", out, data: data)
      assert_equal 1, status.exitstatus, name
      assert_no_match(/\.rb:\d+:in /, err, name)
      assert_not File.exist?(out), "#{name}: no backup of a mix"
      next if name == "all unreadable" # nothing can be said about it, or put in its place

      assert_includes err, "bin/cairn restore FILE --replace", name
      assert File.directory?(ready), "#{name}: it is kept"

      _, err, status = cairn("restore", backup_of("old"), data: data)
      assert_equal 1, status.exitstatus, name
      assert_match(/add --replace/, err, name)
      safety = Dir.glob(File.join(data, "safety/*.tar.gz")).sole
      _, err, status = cairn("restore", safety, "--replace", data: data)
      assert status.success?, "#{name}: #{err}"
      assert_match(/took the place of a restore/, err)
      # What could not be deleted takes up room and no more.
      found = state(data).first
      assert_equal whole("old").first(3), found.first(3), name
      assert_empty found.last.grep(/pending|staging/), name
    end
  end

  test "a restore deletes nothing in the data folder that is not its own" do
    data = marked("mine")
    kept = %w[ .restore-manual .restore .cairn-restore-old restore-pending ].map { |name| File.join(data, name, "note") }
    kept.each do |path|
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "mine")
    end
    assert_equal 1, cairn("restore", File.join(@dir, "missing.tar.gz"), "--replace", data: data)[2].exitstatus
    assert_equal [ "mine" ], kept.map { |path| File.read(path) }.uniq
    assert cairn("restore", backup_of("mine"), "--replace", data: data)[2].success?
    assert_equal [ "mine" ], kept.map { |path| File.read(path) }.uniq
  end

  test "a restore is refused while Cairn runs, and a start waits for a restore, whatever that has done yet" do
    data = marked("old")
    marked("new")
    Open3.popen2({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", "$stdout.sync = true; puts :up; $stdin.read") do |stdin, stdout, running|
      assert_equal "up\n", stdout.gets
      _, err, status = cairn("restore", backup_of("new"), "--replace", data: data)
      assert_equal 1, status.exitstatus
      assert_match(/Cairn is running on .* Stop it first/, err)
      assert_no_match(/\.rb:\d+:in /, err)
      assert cairn("backup", File.join(@dir, "while.tar.gz"), data: data)[2].success?, "a backup does not mind"
      stdin.close
      running.value
    end

    # Nothing is ready yet when the other starts; then it is killed between
    # the renames.
    script = <<~RUBY
      $stdout.sync = true
      Cairn::Restore.prepend(Module.new { def check(dir) = super.tap { puts :checked; $stdin.gets } })
      Cairn::RestoreInstall.define_method(:place_files) { #{KILL} }
      Cairn::Restore.run(#{backup_of("new").inspect}, replace: true)
    RUBY
    Open3.popen2({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", script) do |stdin, stdout, restoring|
      assert_equal "checked\n", stdout.gets
      assert_empty Dir.glob(File.join(data, ".cairn-restore/pending-*"))
      Open3.popen3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", STATE) do |_, out, err, starting|
        line = err.gets until line.nil? == false && line.include?("waiting for a restore")
        assert starting.alive?
        stdin.puts
        assert_equal Signal.list["KILL"], restoring.value.termsig
        assert_equal whole("new"), JSON.parse(out.read.lines.last)
        assert starting.value.success?
      end
    end
  end

  test "an error writing to the disk is never taken for success" do
    data = marked("disk")
    out, err, status = rails("runner", <<~RUBY, data: data)
      module FailingSync
        class << self; attr_accessor :left; end
        def fsync
          raise Errno::EIO if stat.directory? && (FailingSync.left -= 1).zero?
          super
        end
      end
      File.prepend(FailingSync)
      seen = (1..100).each_with_object([]) do |nth, results|
        FailingSync.left = nth
        Cairn::Restore.run(#{backup_of("disk").inspect}, replace: true, now: Time.now.utc + nth)
        break results if FailingSync.left.positive?
        results << "success"
      rescue Cairn::Restore::Refused
        results << (Cairn::RestoreInstall.pending.empty? ? "refused" : "refused with one pending")
      rescue Cairn::RestoreInstall::Unfinished
        results << "unfinished"
      end
      puts seen.to_json
    RUBY
    assert status.success?, err
    seen = JSON.parse(out.lines.last)
    assert_operator seen.size, :>=, 9
    assert_empty seen - [ "refused", "refused with one pending", "unfinished" ]
    assert_includes seen, "unfinished"
    assert_equal whole("disk").first(3), state(data).first.first(3)
  end

  test "a data folder Cairn cannot use is a sentence, not a traceback" do
    skip "root can write everywhere" if Process.uid.zero?

    data = File.join(@dir, "locked")
    FileUtils.mkdir_p(File.join(data, ".cairn-restore"))
    File.write(File.join(data, ".cairn-restore/lock"), "")
    File.chmod(0o400, File.join(data, ".cairn-restore/lock"))
    [ [ "backup", File.join(@dir, "x.tar.gz") ], [ "restore", File.join(@dir, "x.tar.gz") ] ].each do |args|
      _, err, status = cairn(*args, data: data)
      assert_equal 1, status.exitstatus
      assert_match(/cairn: the data folder .* cannot be used: Permission denied/, err)
      assert_no_match(/\.rb:\d+:in /, err)
    end
  end

  test "bin/cairn loads no gem before Bundler has set up the Gemfile's" do
    # As outside bundle exec, where Ruby's own json would be the one found first.
    first = File.join(@dir, "first.rb")
    File.write(first, <<~RUBY)
      module Kernel
        alias_method :require_as_before, :require
        def require(name)
          abort "json was loaded before Bundler" if name == "bundler/setup" && defined?(JSON)
          require_as_before(name)
        end
      end
    RUBY
    data = File.join(@dir, "bare")
    assert rails("db:prepare", data: data)[2].success?
    [ [ "backup", File.join(@dir, "bare.tar.gz") ], [ "restore", File.join(@dir, "bare.tar.gz") ] ].each do |args|
      _, err, status = Bundler.with_unbundled_env do
        Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, "-r", first, Rails.root.join("bin/cairn").to_s, *args)
      end
      assert status.success?, err
    end
  end

  test "only building the assets goes without the data folder, whatever SECRET_KEY_BASE_DUMMY says" do
    # A dry run: the task is what counts, and it would write public/assets.
    data = File.join(@dir, "none")
    _, err, status = rails("assets:precompile", "--dry-run", data: data)
    assert status.success?, err
    assert_not File.exist?(data)

    marked("old")
    marked("new")
    ready = killed(File.join(@dir, "old"), "new", "place_files")
    [ "1", "" ].each do |dummy|
      { "backup" => [ "bin/cairn", "backup", File.join(@dir, "dummy#{dummy}.tar.gz") ], "runner" => [ "bin/rails", "runner", STATE ] }.each do |name, command|
        data = File.join(@dir, "dummy#{dummy}-#{name}").tap { |path| FileUtils.cp_r(ready, path) }
        _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data, "SECRET_KEY_BASE_DUMMY" => dummy }, RbConfig.ruby, *command, chdir: Rails.root.to_s)
        assert status.success?, err
        assert_match(/finished a restore/, err, "#{name} with #{dummy.inspect}")
        assert_equal whole("new"), state(data).first
      end
    end
  end

  test "an unfinished restore is only for the environment it was made in" do
    marked("old")
    marked("new")
    data = killed(File.join(@dir, "old"), "new", "place_files")
    production = settings(data, "production")
    [ [ "bin/cairn", "backup", File.join(@dir, "p.tar.gz") ], [ "bin/cairn", "restore", backup_of("new"), "--replace" ], [ "bin/rails", "db:prepare" ] ].each do |command|
      _, err, status = Open3.capture3(production, RbConfig.ruby, *command, chdir: Rails.root.to_s)
      assert_equal 1, status.exitstatus, err
      assert_match(/a restore of the test environment stopped partway .* RAILS_ENV=test/, err)
      assert_empty Dir.glob(File.join(data, "production*")) + Dir.glob(File.join(data, "files/production"))
    end
    assert_equal whole("new"), state(data).first
  end

  # What can become of a plan: its text after, or nil when it is gone.
  PLAN_STATES = {
    "intact" => ->(plan, _) { plan.to_json },
    "with a seal that does not match" => ->(plan, _) { plan.merge("floor" => 1).to_json },
    "not JSON" => ->(plan, _) { plan.to_json[0, 20] },
    "gone" => ->(_, _) { },
    "with the environment changed" => ->(plan, other) { plan.merge("env" => other).to_json },
    "of another Cairn's format" => ->(plan, _) { resealed(plan.merge("format" => 2)) },
    "of a newer Cairn's database" => ->(plan, _) { resealed(plan.merge("schema" => "29990101000000")) }
  }.freeze

  def self.resealed(plan)
    plan = plan.except("seal")
    plan.merge("seal" => Cairn::RestoreInstall.allocate.send(:seal, plan)).to_json
  end

  { "test" => "production", "production" => "test" }.each do |owner, other|
    test "an unfinished restore of #{owner} is never finished or discarded from #{other}, whatever its plan says" do
      here = File.join(@dir, "shared")
      marked("other", data: here, env: other)
      marked("old", data: here, env: owner)
      marked("new", env: owner)
      from = killed(here, "new", "place_files", env: owner)

      PLAN_STATES.each do |state, change|
        data = File.join(@dir, state.tr(" '", "--")).tap { |path| FileUtils.cp_r(from, path) }
        ready = Dir.glob(File.join(data, ".cairn-restore/pending-*")).sole
        plan = File.join(ready, "install.json")
        text = change.(JSON.parse(File.read(plan)), other)
        text ? File.write(plan, text) : File.delete(plan)

        commands = [ [ "restore", backup_of("other"), "--replace" ] ]
        commands << [ "backup", File.join(@dir, "o.tar.gz") ] if text.nil? # an ordinary start, once
        commands.each do |command|
          _, err, status = cairn(*command, data: data, env: other)
          assert_equal 1, status.exitstatus, "#{command.first}, plan #{state}"
          assert_includes err, "RAILS_ENV=#{owner} bin/cairn restore FILE --replace", state
          assert_equal "new", File.read(File.join(ready, "files/ab/cd/one")), "plan #{state}: nothing is lost"
        end

        _, err, status = cairn("restore", Dir.glob(File.join(data, "safety/*.tar.gz")).sole, "--replace", data: data, env: owner)
        assert status.success?, "plan #{state}: #{err}"
        assert_equal whole("old"), state(data, env: owner).first, state
      end
      assert_equal [ [ "other" ], [ "other" ] ], state(File.join(@dir, "gone"), env: other).first.first(2)
    end
  end

  # Neither to start nor to restore from env, each for the same reason, and
  # nothing lost.
  def refused(reason, data, env: "test")
    folder = File.join(data, ".cairn-restore")
    before = Dir.glob("**/*", File::FNM_DOTMATCH, base: folder).sort
    [ [ "restore", Dir.glob(File.join(data, "safety/*.tar.gz")).first, "--replace" ], [ "backup", File.join(@dir, "u.tar.gz") ] ].each do |command|
      _, err, status = cairn(*command, data: data, env: env)
      assert_equal 1, status.exitstatus, err
      assert_match reason, err
      assert_no_match(/\.rb:\d+:in /, err)
      assert_equal before, Dir.glob("**/*", File::FNM_DOTMATCH, base: folder).sort
    end
  end

  test "an unfinished restore under a name that is not its own is refused with the right one" do
    old = marked("old")
    marked("new")
    from = killed(old, "new", "place_files")
    names = %w[ pending-1-production pending-1 pending-test pending-x-test Pending-1-test restore done-x ]
    names.each do |name|
      data = File.join(@dir, "as-#{name}").tap { |path| FileUtils.cp_r(from, path) }
      ready = File.join(data, ".cairn-restore/pending-1-test")
      renamed = File.join(data, ".cairn-restore", name)
      File.rename(ready, renamed)
      right = /Rename it to pending-1-test and start Cairn with RAILS_ENV=test/
      refused(right, data)
      refused(right, data, env: "production") if name == "pending-1-production"
      next unless name.in?(%w[ pending-1-production Pending-1-test ])

      File.rename(renamed, ready)
      assert_equal whole("new"), state(data).first, name
    end

    # Nor can anything else say whose this one is.
    ready = File.join(from, ".cairn-restore/pending-1-test")
    File.write(File.join(ready, "install.json"), "{}")
    File.rename(ready, File.join(from, ".cairn-restore/pending-1"))
    refused(/looks like an unfinished restore.* name it pending-1-ENV/, from)
  end

  # What systems leave in any folder, ._lock being macOS's on an exFAT drive,
  # and what a person may.
  LEFT_BY_OTHERS = [ "._lock", "._.DS_Store", ".DS_Store", "lost+found", "@eaDir", ".nfs000000000001", "Thumbs.db", "desktop.ini",
    "note", "pending-notes", "pending-1", "restore" ].freeze

  test "what is not a restore does not stop Cairn from starting or restoring, and is left alone" do
    from = marked("own")
    { "files" => LEFT_BY_OTHERS, "folders" => LEFT_BY_OTHERS.map { |name| "#{name}/inside" } }.each do |kind, names|
      data = File.join(@dir, "left-#{kind}").tap { |path| FileUtils.cp_r(from, path) }
      # The folder open to all, as everything is on such a drive.
      File.chmod(0o777, folder = File.join(data, ".cairn-restore"))
      paths = names.map { |name| File.join(folder, name) }
      paths.each do |path|
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, "mine")
      end
      assert_equal [ [ "own" ], [ "own" ], "own" ], state(data).first.first(3)
      _, err, status = cairn("restore", backup_of("own"), "--replace", data: data)
      assert status.success?, err
      assert_equal [ "mine" ], paths.map { |path| File.read(path) }.uniq
    end

    # A new install, where ._lock is there as soon as the lock is.
    data = File.join(@dir, "fresh")
    FileUtils.mkdir_p(File.join(data, ".cairn-restore"))
    File.write(File.join(data, ".cairn-restore/._lock"), "")
    _, err, status = rails("db:prepare", data: data)
    assert status.success?, err
  end

  test "a restore is finished though the system adds files of its own to it, and what is over is in no one's way" do
    data = marked("own")
    marked("new")
    data = killed(data, "new", "install_database")
    folder = File.join(data, ".cairn-restore")
    ready = File.join(folder, "pending-1-test")
    [ "._install.json", "files/.DS_Store", "files/ab/._cd" ].each { |path| File.write(File.join(ready, path), "x") }
    assert_equal whole("new"), state(data).first

    FileUtils.mkdir_p([ File.join(folder, "done-1/x"), File.join(folder, "done-2-test") ])
    _, err, status = cairn("restore", backup_of("own"), "--replace", data: data)
    assert status.success?, err
    assert_equal whole("own"), state(data).first
  end

  test "with unfinished restores of two environments, each finishes its own" do
    data = File.join(@dir, "both")
    marked("made", data: data, env: "production")
    marked("old", data: data)
    marked("new")
    marked("live", env: "production")
    # One of production, set aside while test is killed in one of its own.
    data = killed(data, "live", "place_files", env: "production")
    ready = File.join(data, ".cairn-restore/pending-1-production")
    File.rename(ready, aside = File.join(@dir, "aside"))
    data = killed(data, "new", "place_files")
    FileUtils.mv(aside, File.join(data, ".cairn-restore/pending-1-production"))
    File.rename(File.join(data, ".cairn-restore/pending-1-test"), File.join(data, ".cairn-restore/pending-2-test"))

    _, err, status = cairn("backup", File.join(@dir, "both.tar.gz"), data: data)
    assert_equal 1, status.exitstatus
    assert_match(/finished a restore/, err)
    assert_match(/a restore of the production environment stopped partway .*pending-1-production.* Start Cairn with RAILS_ENV=production/, err)
    assert_equal [ [ "live" ], [ "live" ] ], state(data, env: "production").first.first(2)
    assert_equal [ [ "new" ], [ "new" ] ], state(data).first.first(2)
  end

  test "a damaged database an unfinished restore left does not stop another taking its place, nor bring ids back" do
    marked("old")
    marked("new")
    from = killed(File.join(@dir, "old"), "new", "set_aside_files")
    far = 9_000_000_000_000 # as if the clock were behind
    [ true, false ].each do |sound|
      data = File.join(@dir, "header-#{sound}").tap { |path| FileUtils.cp_r(from, path) }
      File.write(File.join(data, "test.sqlite3"), "not a database, " * 8, 0)
      plan = Dir.glob(File.join(data, ".cairn-restore/pending-*/install.json")).sole
      if sound
        script = <<~RUBY
          require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}
          plan = JSON.parse(File.read(ARGV[0])).except("seal").merge("floor" => #{far})
          File.write(ARGV[0], plan.merge("seal" => Cairn::RestoreInstall.allocate.send(:seal, plan)).to_json)
        RUBY
        assert system(RbConfig.ruby, "-e", script, plan)
      else
        File.write(plan, "{}")
      end
      assert_equal 1, cairn("backup", File.join(@dir, "h.tar.gz"), data: data)[2].exitstatus
      _, err, status = cairn("restore", Dir.glob(File.join(data, "safety/*.tar.gz")).sole, "--replace", data: data)
      assert status.success?, err
      assert_equal whole("old"), state(data).first
      given = SQLite3::Database.new(File.join(data, "test.sqlite3")) { |db| break db.execute("SELECT seq FROM sqlite_sequence WHERE name IN ('events', 'link_events')").flatten }
      assert_equal 2, given.size
      sound ? assert_no_match(/WARNING/, err) : assert_match(/WARNING: the last event id given out here could not be read/, err)
      assert_operator given.min, :>=, sound ? far : 1.hour.ago.to_i * 1000
    end
  end

  test "a restore killed once it is decided has already warned of event ids it could not tell" do
    old = marked("old")
    marked("new")
    data = killed(old, "new", "set_aside_files")
    File.write(File.join(data, "test.sqlite3"), "not a database, " * 8, 0)
    File.write(Dir.glob(File.join(data, ".cairn-restore/pending-*/install.json")).sole, "{}")
    # As bin/cairn restore does it, killed as it comes to the files.
    script = <<~RUBY
      require "./config/boot"
      require "./lib/cairn/restore_install"
      Cairn::RestoreInstall.enter_to_restore
      require "./config/environment"
      Cairn::RestoreInstall.define_method(:place_files) { #{KILL} }
      Cairn::Restore.run(#{backup_of("old").inspect}, replace: true)
    RUBY
    _, err, status = Open3.capture3(settings(data, "test"), RbConfig.ruby, "-e", script, chdir: Rails.root.to_s)
    assert_equal Signal.list["KILL"], status.termsig, err
    assert_match(/WARNING: the last event id given out here could not be read/, err)
    assert_equal whole("old"), state(data).first
  end

  test "the safety copy is on the disk before the restore is decided" do
    data = marked("safe")
    out, err, status = rails("runner", <<~RUBY, data: data)
      seen = []
      File.prepend(Module.new do
        define_method(:fsync) { super().tap { seen << path } }
      end)
      File.singleton_class.prepend(Module.new do
        define_method(:rename) { |from, to| super(from, to).tap { seen << "renamed to \#{to}" } }
      end)
      Cairn::Restore.run(#{backup_of("safe").inspect}, replace: true)
      puts seen.to_json
    RUBY
    assert status.success?, err
    seen = JSON.parse(out.lines.last)
    decided = seen.index { |line| line.match?(%r{renamed to .*/pending-1-test\z}) }
    copy = seen.index { |line| line.match?(%r{\A[^ ]*/safety/before-restore-.*partial\z}) }
    named = seen.index { |line| line.match?(%r{renamed to .*/safety/before-restore-}) }
    assert_operator copy, :<, named
    [ File.join(data, "safety"), data ].each do |folder|
      synced = seen.each_index.find { |index| index > named && seen[index] == folder }
      assert_operator synced, :<, decided
    end
  end

  test "a restore over a database that cannot be read says so" do
    data = marked("bad")
    File.write(File.join(data, "test.sqlite3"), "not a database, " * 8, 0)
    _, err, status = cairn("restore", backup_of("bad"), "--replace", data: data)
    assert_equal 1, status.exitstatus
    assert_match(/cannot be read, so no safety copy can be made/, err)
    assert_no_match(/\.rb:\d+:in /, err)
    FileUtils.mv(File.join(data, "test.sqlite3"), @dir)
    _, err, status = cairn("restore", backup_of("bad"), "--replace", data: data)
    assert status.success?, err
    assert_equal whole("bad"), state(data).first
  end

  # Two that both saw the unfinished restore, held just before they would have
  # the lock alone. The first finishes it, and goes on running.
  test "two starts at once both start, and the second does not wait for the first to end" do
    marked("old")
    marked("new")
    data = killed(File.join(@dir, "old"), "new", "place_files")
    script = <<~RUBY
      $stdout.sync = true
      require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}
      File.prepend(Module.new do
        def flock(how)
          if how & File::LOCK_EX != 0 && !$held
            $held = true
            $stdout.puts "about to"
            $stdin.gets
          end
          super
        end
      end)
      Cairn::RestoreInstall.enter
      puts "started"
      $stdin.gets
    RUBY
    env = { "CAIRN_DATA" => data, "RAILS_ENV" => "test" }
    Open3.popen2(env, RbConfig.ruby, "-e", script) do |first_in, first_out, first|
      Open3.popen2(env, RbConfig.ruby, "-e", script) do |second_in, second_out, second|
        both = [ first_out, second_out ].map { |out| out.wait_readable(20) && out.gets }
        assert_equal [ "about to\n" ] * 2, both
        first_in.puts
        assert first_out.wait_readable(20)
        assert_equal "started\n", first_out.gets
        second_in.puts
        assert second_out.wait_readable(20), "the second start still waits"
        assert_equal "started\n", second_out.gets
        assert first.alive?
        [ first_in, second_in ].each(&:puts)
      ensure
        # popen2 waits for them, so one that is stuck would never be reported.
        [ first, second ].each { |start| Process.kill("KILL", start.pid) if start.alive? }
      end
    end
    assert_equal whole("new"), state(data).first

    # And together, with nothing holding either.
    data = killed(File.join(@dir, "old"), "new", "place_files")
    plain = %(require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}; Cairn::RestoreInstall.enter; puts "started")
    outs = 4.times.map { Thread.new { Timeout.timeout(30) { Open3.capture2(env.merge("CAIRN_DATA" => data), RbConfig.ruby, "-e", plain).first } } }.map(&:value)
    assert_equal [ "started\n" ] * 4, outs
    assert_equal whole("new"), state(data).first
  end

  test "every start that waited for a restore is in once that ends, though the others keep running" do
    data = File.join(@dir, "waiting")
    env = { "CAIRN_DATA" => data, "RAILS_ENV" => "test" }
    script = ->(call) { <<~RUBY }
      $stdout.sync = $stderr.sync = true
      require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}
      # On macOS one that blocks can wait for the others to end: none may.
      File.prepend(Module.new do
        def flock(how)
          abort "a flock that blocks" if how != File::LOCK_UN && how & File::LOCK_NB == 0
          super
        end
      end)
      Cairn::RestoreInstall.#{call}
      puts "in"
      $stdin.gets
    RUBY
    [ "TERM", "KILL" ].each do |signal|
      restoring_in, restoring_out, restoring = Open3.popen2(env, RbConfig.ruby, "-e", script.("enter_to_restore"))
      assert_equal "in\n", restoring_out.gets
      starts = 3.times.map { Open3.popen3(env, RbConfig.ruby, "-e", script.("enter")) }
      starts.each do |_, _, err, _|
        assert err.wait_readable(20)
        assert_equal "cairn: waiting for a restore to finish\n", err.gets
      end
      sleep 1
      assert starts.none? { |_, out, _, _| out.wait_readable(0) }, "none is in while it runs"

      Process.kill(signal, restoring.pid)
      restoring.value
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
      starts.each do |_, out, _, start|
        assert out.wait_readable([ deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0 ].max), "one still waits"
        assert_equal "in\n", out.gets
        assert start.alive?
      end
    ensure
      [ restoring, *starts.to_a.map(&:last) ].compact.each { |process| Process.kill("KILL", process.pid) if process.alive? }
      [ restoring_in, restoring_out, *starts.to_a.flat_map { |start| start.first(3) } ].compact.each(&:close)
    end
  end

  test "a system without locks is an error, not a start without one" do
    data = File.join(@dir, "lockless")
    script = <<~RUBY
      require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}
      File.prepend(Module.new { def flock(how) = how == File::LOCK_UN ? super : raise(Errno::ENOTSUP) })
      begin
        Cairn::RestoreInstall.enter
      rescue Cairn::RestoreInstall::Error => error
        abort error.message
      end
    RUBY
    _, err, status = Open3.capture3({ "CAIRN_DATA" => data }, RbConfig.ruby, "-e", script)
    assert_equal 1, status.exitstatus
    assert_match(/the data folder .* cannot be used: Operation not supported/, err)
  end

  test "a long check says how far it is" do
    path = File.join(@dir, "large").tap { |name| File.write(name, "x" * 3.megabytes) }
    install = Cairn::RestoreInstall.new(@dir)
    seconds = 0
    install.define_singleton_method(:clock) { seconds += 6 }
    _, err = capture_io { assert_equal Digest::SHA256.file(path).hexdigest, install.send(:read_through, path) }
    assert_match(/checking the restore, 0\.0 GiB read so far/, err)
  end

  test "a restore is refused before it changes anything when a folder is on another disk, behind a link too" do
    elsewhere = [ "/dev/shm", Dir.tmpdir ].find { |path| File.directory?(path) && File.writable?(path) && File.stat(path).dev != File.stat(Rails.root).dev }
    skip "no second disk here" unless elsewhere

    Dir.mktmpdir("cairn", elsewhere) do |other|
      Dir.mktmpdir("data", Rails.root.join("tmp")) do |root|
        ENV["CAIRN_DATA"] = root
        File.symlink(other, File.join(root, "files"))
        Cairn::RestoreInstall.alone do
          staging = Cairn::RestoreInstall.new_staging
          staging.join("database.sqlite3").write("x")
          error = assert_raises(Cairn::RestoreInstall::Error) { Cairn::RestoreInstall.new(staging).start(schema: "1", floor: 1) }
          assert_match(%r{files/test is on another disk}, error.message)
          assert_empty Cairn::RestoreInstall.pending
        end
        assert_empty Dir.children(other)
      end
    end
  end

  test "usage" do
    err = StringIO.new
    assert_equal 2, Cairn::BackupCommand.new("backup", [], stderr: err).run
    assert_equal 2, Cairn::BackupCommand.new("backup", [ "a", "b" ], stderr: err).run
    assert_equal 2, Cairn::BackupCommand.new("backup", [ "a", "--replace" ], stderr: err).run
    assert_match(/bin\/cairn restore FILE \[--replace\] \[--keep-connections\]/, err.string)
  end

  test "open_stream yields gzipped tar chunks while writing and cleans up on early abort" do
    data = File.join(@dir, "stream-data")
    FileUtils.mkdir_p(data)

    with_env("CAIRN_DATA" => data) do
      chunks = []
      Cairn::Backup.open_stream(chunk_size: 1024).each do |chunk|
        chunks << chunk
        assert_operator chunk.bytesize, :<=, 1024
        assert_empty Dir.glob(File.join(data, "**", "*.tar.gz")), "no .tar.gz file written to disk"
      end

      assert_operator chunks.size, :>, 1, "streamed in multiple chunks"
      assert_empty Dir.children(data), "temporary snapshot directory removed after stream"

      entries = []
      Zlib::GzipReader.wrap(StringIO.new(chunks.join)) do |gz|
        Gem::Package::TarReader.new(gz) do |tar|
          tar.each { |entry| entries << entry.full_name }
        end
      end
      assert_includes entries, Cairn::Backup::MANIFEST
      assert_includes entries, Cairn::Backup::DATABASE

      # Early disconnect still removes the temporary snapshot directory.
      Cairn::Backup.open_stream(chunk_size: 1024).each { break }
      assert_empty Dir.children(data), "temporary snapshot directory removed on early abort"
    end
  end

  test "write_nightly writes into backups/ and prunes beyond the retention limit" do
    data = File.join(@dir, "nightly-data")
    FileUtils.mkdir_p(data)

    with_env("CAIRN_DATA" => data) do
      assert_nil Cairn::Backup.latest_nightly

      base = Time.utc(2026, 12, 1, 3, 17, 0)
      16.times do |i|
        Cairn::Backup.write_nightly(keep: Cairn::Backup::KEEP_NIGHTLY, now: base + i.days)
      end

      kept = Cairn::Backup.nightly_backups
      assert_equal 14, kept.size
      assert_equal "cairn-backup-20261216-031700.tar.gz", kept.first.basename.to_s
      assert_equal "cairn-backup-20261203-031700.tar.gz", kept.last.basename.to_s

      latest = Cairn::Backup.latest_nightly
      assert_equal "cairn-backup-20261216-031700.tar.gz", latest.filename
      assert_equal Time.utc(2026, 12, 16, 3, 17, 0), latest.ran_at
      assert_operator latest.bytes, :>, 0
      assert_equal 14, latest.count
    end
  end
end
