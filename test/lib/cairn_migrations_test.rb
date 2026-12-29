require "test_helper"
require "open3"

# Migrating data that is there already, in a data folder of its own (a test's
# transaction and schema would hide what a migration does to it).
class CairnMigrationsTest < ActiveSupport::TestCase
  test "adding milestones keeps the links of the cards it adds them to" do
    Dir.mktmpdir("cairn-migrations-test") do |data|
      out, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", <<~'RUBY', chdir: Rails.root.to_s)
        ActiveRecord::Migration.verbose = false
        database = ActiveRecord::Base.connection
        migrations = ActiveRecord::Base.connection_pool.migration_context
        fill = lambda do |table, **given|
          columns = database.columns(table).reject { |column| column.null || column.default || column.name == "id" }
          row = columns.to_h { |column| [ column.name, { integer: 1, boolean: false, datetime: Time.current, date: Date.current }.fetch(column.type, "x") ] }
          database.disable_referential_integrity { database.insert_fixture(row.merge(given.stringify_keys), table) }
        end
        migrations.migrate(20261221184809)
        %w[ members projects boards columns cards link_connections ].each { |table| fill.(table, id: 1) }
        fill.("link_external_links", card_id: 1)
        migrations.migrate
        puts [ database.select_value("SELECT COUNT(*) FROM link_external_links WHERE card_id = 1"),
          database.foreign_keys(:cards).any? { |key| key.to_table == "milestones" && key.on_delete == :nullify },
          database.select_rows("PRAGMA foreign_key_check").size ].inspect
      RUBY
      assert status.success?, err
      assert_equal "[1, true, 0]", out.lines.last.strip
    end
  end

  test "removing the sessions without a token keeps the others, and every program's token answers before and after" do
    Dir.mktmpdir("cairn-migrations-test") do |data|
      out, err, status = Open3.capture3({ "RAILS_ENV" => "test", "CAIRN_DATA" => data }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", <<~'RUBY', chdir: Rails.root.to_s)
        ActiveRecord::Migration.verbose = false
        migrations = ActiveRecord::Base.connection_pool.migration_context
        migrations.migrate(20261222110000)
        owner = Member.create_owner!(name: "Pat", email_address: "pat@example.com", password: "password123")
        project = Project.start(by: owner, name: "Alpha")
        agent = Member.create!(name: "Agent", kind: "agent", owned_by: owner)
        project.memberships.create!(member: agent)
        bearers = [ AgentToken.issue!(agent), AccessToken.issue_personal!(owner, name: "CLI", by: owner).last ]
        old, kept = Array.new(2) { owner.sessions.create! }
        old.update_column(:token, nil)
        [ old, kept ].each_with_index { |session, n| PushSubscription.insert!({ member_id: owner.id, session_id: session.id, endpoint: "https://push.example/#{n}", p256dh: "x", auth: "x", device_name: "x", created_at: Time.current, updated_at: Time.current }) }

        app = ActionDispatch::Integration::Session.new(Rails.application)
        call = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_projects", arguments: {} } }.to_json
        answers = lambda do
          bearers.flat_map do |token|
            headers = { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }
            app.get("/api/projects", headers: headers)
            api = [ app.response.status, app.response.body.include?("Alpha") ]
            app.post("/mcp", params: call, headers: headers)
            api + [ app.response.status, app.response.body.include?("Alpha") ]
          end
        end

        before = answers.call
        migrations.migrate
        puts [ before, answers.call, Session.ids == [ kept.id ], PushSubscription.pluck(:session_id) == [ kept.id ], Session.resume(kept.token) == kept ].inspect
      RUBY
      assert status.success?, err
      answered = [ 200, true ] * 4
      assert_equal [ answered, answered, true, true, true ].inspect, out.lines.last.strip
    end
  end
end
