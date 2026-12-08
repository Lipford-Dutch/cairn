class CreateLabelsAndCardLabels < ActiveRecord::Migration[8.1]
  def change
    create_table :labels do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      t.string :color, null: false, default: "stone"

      t.timestamps
    end

    add_index :labels, [ :project_id, :name ], unique: true

    create_table :card_labels do |t|
      t.references :card, null: false, foreign_key: true
      t.references :label, null: false, foreign_key: true

      t.timestamps
    end

    add_index :card_labels, [ :card_id, :label_id ], unique: true
  end
end
