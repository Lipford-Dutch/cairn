class CreateItemLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :item_links do |t|
      t.references :project, null: false, foreign_key: true
      t.references :source, polymorphic: true, null: false, index: false
      t.references :target, polymorphic: true, null: false
      t.timestamps
    end
    add_index :item_links, %i[ source_type source_id target_type target_id ], unique: true, name: "index_item_links_uniqueness"
  end
end
