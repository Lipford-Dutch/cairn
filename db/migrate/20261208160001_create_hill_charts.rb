class CreateHillCharts < ActiveRecord::Migration[8.1]
  def change
    create_table :hill_chart_points do |t|
      t.references :project, null: false, foreign_key: true
      t.references :trackable, polymorphic: true, null: false, index: { unique: true }
      t.integer :position, null: false, default: 0
      t.string :color, null: false, default: "pine"
      t.references :updated_by, foreign_key: { to_table: :members }
      t.timestamps
    end

    create_table :hill_chart_snapshots do |t|
      t.references :hill_chart_point, null: false, foreign_key: { on_delete: :cascade }
      t.integer :position, null: false
      t.references :recorded_by, foreign_key: { to_table: :members }
      t.datetime :created_at, null: false
    end
  end
end
