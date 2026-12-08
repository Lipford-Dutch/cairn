class CreateCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :calendar_events do |t|
      t.references :project, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.boolean :all_day, null: false, default: false
      t.string :location
      t.string :url
      t.string :recurrence_rule, null: false, default: "none"
      t.date :recurrence_until

      t.timestamps
    end

    add_index :calendar_events, [ :project_id, :starts_at ]
    add_index :calendar_events, [ :starts_at, :ends_at ]
  end
end
