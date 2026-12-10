class AddVisibleToClientsToVaultItems < ActiveRecord::Migration[8.1]
  def change
    add_column :project_files, :visible_to_clients, :boolean, null: false, default: false
    add_column :project_links, :visible_to_clients, :boolean, null: false, default: false
  end
end
