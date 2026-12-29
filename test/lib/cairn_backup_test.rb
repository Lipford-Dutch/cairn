require "rubygems/package"
require "test_helper"
require "open3"

# bin/cairn backup and restore (M12). The round trip runs in a subprocess with
# its own data folder (see test/test_helpers/backup_probe.rb); the refusals
# that come before anything is touched run here.
class CairnBackupTest < ActiveSupport::TestCase
  PROBE = Rails.root.join("test/test_helpers/backup_probe.rb").to_s

  setup { @dir = Dir.mktmpdir("cairn-backup-test") }
  teardown { FileUtils.rm_rf(@dir) }

  def rails(*args, data:)
    Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, *args,
      chdir: Rails.root.to_s)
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

  # What each of the three holds, read as Cairn starts, and what is left over.
  STATE = <<~RUBY
    file = Dir.glob(File.join(Cairn::Backup.files_root, "**/*")).select { |path| File.file?(path) }.map { |path| File.read(path) }
    keys = File.exist?(Cairn::Backup.keys_path) ? File.read(Cairn::Backup.keys_path) : nil
    left = Dir.children(Cairn::Data.root).grep(/restore/) - [ Cairn::RestoreInstall::LOCK ]
    puts [ Project.pluck(:name), file, keys, left ].to_json
  RUBY

  # A data folder whose database, files and keys all say name.
  def marked(name, keys: true)
    data = File.join(@dir, name)
    assert rails("db:prepare", data: data)[2].success?
    _, err, status = rails("runner", <<~RUBY, data: data)
      owner = Member.add!(name: "Here", email_address: "here@example.org", password: "here-pass-12", password_confirmation: "here-pass-12")
      Project.start(by: owner, name: #{name.inspect})
      path = File.join(Cairn::Backup.files_root, "ab/cd/one")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, #{name.inspect})
      #{"File.write(Cairn::Backup.keys_path, #{name.inspect})" if keys}
      Cairn::Backup.write(#{"#{data}.tar.gz".inspect})
    RUBY
    assert status.success?, err
    data
  end

  test "a restore killed at any point is finished whole when Cairn next starts" do
    old = marked("old")
    marked("new")
    marked("keyless", keys: false)
    [ [ "install_database", "new" ], [ "set_aside_files", "new" ], [ "place_files", "new" ], [ "install_keys", "new" ], [ "close", "new" ], [ "close", "keyless" ] ].each do |step, name|
      data = File.join(@dir, "killed-#{step}-#{name}")
      FileUtils.cp_r(old, data)
      _, _, status = rails("runner", <<~RUBY, data: data)
        Cairn::RestoreInstall.define_method(#{step.to_sym.inspect}) { Process.kill("KILL", Process.pid); sleep }
        Cairn::Restore.run(#{File.join(@dir, "#{name}.tar.gz").inspect}, replace: true)
      RUBY
      assert_equal Signal.list["KILL"], status.termsig, "#{step}: it was killed"
      assert File.exist?(File.join(data, "restore-unfinished.json")), step

      out, err, status = rails("runner", STATE, data: data)
      assert status.success?, err
      assert_match(/finished a restore that had stopped partway/, err)
      assert_equal [ [ name ], [ name ], (name if name == "new"), [] ], JSON.parse(out.lines.last), step
    end
  end

  test "a restore stopped with Ctrl-C partway is finished when Cairn next starts" do
    data = marked("was")
    marked("is")
    _, _, status = rails("runner", <<~RUBY, data: data)
      Cairn::RestoreInstall.define_method(:place_files) { raise Interrupt }
      Cairn::Restore.run(#{File.join(@dir, "is.tar.gz").inspect}, replace: true)
    RUBY
    assert_not status.success?
    out, err, status = rails("runner", STATE, data: data)
    assert status.success?, err
    assert_equal [ [ "is" ], [ "is" ], "is", [] ], JSON.parse(out.lines.last)
  end

  test "Cairn does not start on a restore it cannot finish, and restoring the safety copy puts everything back" do
    fresh = marked("before")
    marked("after")
    cannot_finish(fresh, "place_files") { |scratch| FileUtils.rm_rf(scratch) }
    cannot_finish(fresh, "install_database") { |scratch| File.write(File.join(scratch, "database.sqlite3"), "not a database" * 100) }
  end

  test "a restore is refused before it changes anything when a folder is on another disk" do
    elsewhere = [ "/dev/shm", Dir.tmpdir ].find { |path| File.directory?(path) && File.writable?(path) && File.stat(path).dev != File.stat(Rails.root).dev }
    skip "no second disk here" unless elsewhere

    Dir.mktmpdir("cairn", elsewhere) do |other|
      Dir.mktmpdir("data", Rails.root.join("tmp")) do |root|
        with_env("CAIRN_DATA" => root) do
          scratch = File.join(root, ".restore-x").tap { |path| Dir.mkdir(path) }
          install = Cairn::RestoreInstall.new(scratch, keys: false, to: { "database.sqlite3" => File.join(root, "db"), "files" => File.join(other, "files"), "vapid.json" => File.join(root, "vapid.json") })
          assert_match(/on another disk/, assert_raises(Cairn::RestoreInstall::Elsewhere) { install.start }.message)
          assert_equal [ ".restore-x" ], Dir.children(root)
        end
      end
    end
  end

  # Kills a restore of "after" at step, spoils its scratch folder, and expects
  # Cairn to refuse to start until the safety copy is restored.
  def cannot_finish(fresh, step)
    data = File.join(@dir, "stuck-#{step}")
    FileUtils.cp_r(fresh, data)
    rails("runner", <<~RUBY, data: data)
      Cairn::RestoreInstall.define_method(#{step.to_sym.inspect}) { Process.kill("KILL", Process.pid); sleep }
      Cairn::Restore.run(#{File.join(@dir, "after.tar.gz").inspect}, replace: true)
    RUBY
    yield Dir.glob(File.join(data, ".restore*/")).sole

    [ [ "runner", STATE ], [ "db:prepare" ] ].each do |command|
      _, err, status = rails(*command, data: data)
      assert_not status.success?, command.first
      assert_match(/a restore stopped partway/, err)
      assert_match(%r{#{Regexp.escape(data)}/safety}, err)
    end

    safety = Dir.glob(File.join(data, "safety/*.tar.gz")).sole
    _, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/cairn").to_s, "restore", safety, "--replace")
    assert status.success?, err
    out, err, status = rails("runner", STATE, data: data)
    assert status.success?, err
    assert_equal [ [ "before" ], [ "before" ], "before", [] ], JSON.parse(out.lines.last)
  end

  test "a restore that fails before anything is put in place leaves no marker, and one at a time runs" do
    root = Pathname.new(@dir).join("alone").tap(&:mkpath)
    with_env("CAIRN_DATA" => root.to_s) do
      assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(tarball(File.join(@dir, "none.tar.gz"), "readme.txt" => "hi")) }
      assert_equal [ Cairn::RestoreInstall::LOCK ], Dir.children(root)
      Cairn::RestoreInstall.locked do
        error = assert_raises(Cairn::Restore::Refused) { Cairn::Restore.run(File.join(@dir, "none.tar.gz")) }
        assert_match(/another restore is running/, error.message)
      end
    end
  end

  test "Cairn starting while a restore still runs waits for it, and does nothing itself" do
    root = Pathname.new(@dir).join("busy").tap(&:mkpath)
    script = %(require #{Rails.root.join("lib/cairn/restore_install").to_s.inspect}; Cairn::RestoreInstall.finish_pending; puts "started")
    with_env("CAIRN_DATA" => root.to_s) do
      marker = root.join(Cairn::RestoreInstall::MARKER)
      Open3.popen2e(RbConfig.ruby, "-e", script) { |_, out, _| assert_equal "started\n", out.read }
      Cairn::RestoreInstall.locked do
        marker.write("{}")
        @reader, writer = IO.pipe
        @starting = Process.spawn(RbConfig.ruby, "-e", script, out: writer, err: writer)
        writer.close
        assert_nil @reader.wait_readable(1), "it waits"
        marker.delete
      end
      Process.wait(@starting)
      assert_equal "started\n", @reader.read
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
