# The search index learns, for each row, whether a client may see it and
# whether it is finished, so search narrows by both in the query. The index
# is a cache of the records: it is made again with the new columns and
# filled from the records (the same as `bin/cairn search rebuild`).
class AddClientVisibleAndDoneToSearchEntries < ActiveRecord::Migration[8.1]
  COLUMNS = [
    "title", "body",
    "searchable_type UNINDEXED", "searchable_id UNINDEXED",
    "project_id UNINDEXED", "private_to_id UNINDEXED",
    "client_visible UNINDEXED", "done UNINDEXED",
    "tokenize='unicode61 remove_diacritics 2'"
  ].freeze

  # A new install has nothing to index, so only an install with an index
  # fills it again.
  def up
    indexed = virtual_tables.to_h.key?("search_entries") && select_value("SELECT COUNT(*) FROM search_entries").to_i.positive?
    drop_table :search_entries, if_exists: true
    create_virtual_table :search_entries, :fts5, COLUMNS
    SearchEntry.rebuild! if indexed
  end

  def down
    drop_table :search_entries, if_exists: true
    create_virtual_table :search_entries, :fts5, COLUMNS - [ "client_visible UNINDEXED", "done UNINDEXED" ]
  end
end
