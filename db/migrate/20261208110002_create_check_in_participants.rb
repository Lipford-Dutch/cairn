class CreateCheckInParticipants < ActiveRecord::Migration[8.1]
  def change
    create_table :check_in_participants do |t|
      t.references :check_in, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true

      t.timestamps
    end

    add_index :check_in_participants, [ :check_in_id, :member_id ], unique: true
  end
end
