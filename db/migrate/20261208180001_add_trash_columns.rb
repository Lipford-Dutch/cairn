class AddTrashColumns < ActiveRecord::Migration[8.1]
  TABLES = %i[ cards todos messages notes project_files project_links ].freeze

  def change
    TABLES.each do |table|
      add_column table, :trashed_at, :datetime
      add_reference table, :trashed_by, foreign_key: { to_table: :members }, null: true
      add_index table, :trashed_at
    end
  end
end
