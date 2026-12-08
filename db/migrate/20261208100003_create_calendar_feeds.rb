class CreateCalendarFeeds < ActiveRecord::Migration[8.1]
  def change
    create_table :calendar_feeds do |t|
      t.references :member, null: false, foreign_key: true
      t.references :project, null: true, foreign_key: true
      t.string :digest, null: false
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :calendar_feeds, :digest, unique: true
    add_index :calendar_feeds, [ :member_id, :project_id, :revoked_at ]
  end
end
