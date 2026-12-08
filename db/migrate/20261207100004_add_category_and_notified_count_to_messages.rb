class AddCategoryAndNotifiedCountToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :category, :string
    add_column :messages, :notified_count, :integer, null: false, default: 0
    add_index :messages, [ :project_id, :category ]
  end
end
