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
end
