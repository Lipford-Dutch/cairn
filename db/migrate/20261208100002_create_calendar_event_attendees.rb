class CreateCalendarEventAttendees < ActiveRecord::Migration[8.1]
  def change
    create_table :calendar_event_attendees do |t|
      t.references :calendar_event, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true

      t.timestamps
    end

    add_index :calendar_event_attendees, [ :calendar_event_id, :member_id ], unique: true
  end
end
