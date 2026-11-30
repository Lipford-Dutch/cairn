# The search index (M11): an SQLite FTS5 table with one row per card, step,
# to-do, message, note and comment. Only title and body are searched; the
# rest say what the row is and who may find it. It is a cache of the records:
# `bin/cairn search rebuild` fills it from scratch (see SearchEntry).
class CreateSearchEntries < ActiveRecord::Migration[8.1]
  def change
    create_virtual_table :search_entries, :fts5, [
      "title", "body",
      "searchable_type UNINDEXED", "searchable_id UNINDEXED",
      "project_id UNINDEXED", "private_to_id UNINDEXED",
      "tokenize='unicode61 remove_diacritics 2'"
    ]
  end
end
