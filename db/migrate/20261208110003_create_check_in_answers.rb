class CreateCheckInAnswers < ActiveRecord::Migration[8.1]
  def change
    create_table :check_in_answers do |t|
      t.references :check_in, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.date :asked_on, null: false

      t.timestamps
    end

    add_index :check_in_answers, [ :check_in_id, :member_id, :asked_on ], unique: true, name: "index_check_in_answers_uniqueness"
    add_index :check_in_answers, [ :check_in_id, :asked_on ]
  end
end
