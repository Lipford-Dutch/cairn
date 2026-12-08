class CreateCheckIns < ActiveRecord::Migration[8.1]
  def change
    create_table :check_ins do |t|
      t.references :project, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :question, null: false
      t.string :frequency, null: false, default: "weekly"
      t.string :days_of_week, null: false, default: "1"
      t.string :ask_time, null: false, default: "09:00"
      t.string :timezone, null: false, default: "UTC"
      t.boolean :paused, null: false, default: false
      t.date :last_asked_on
      t.date :next_ask_on

      t.timestamps
    end

    add_index :check_ins, [ :paused, :next_ask_on ]
  end
end
