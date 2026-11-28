# Who was mentioned where. Read by assignments and activity (M7) and
# notifications (M10); see docs/PLAN.md section 5.
class CreateMentions < ActiveRecord::Migration[8.1]
  def change
    create_table :mentions do |t|
      t.references :source, polymorphic: true, null: false, index: false
      t.references :project, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true, index: false
      t.references :mentioned_by, foreign_key: { to_table: :members }
      t.timestamps
    end
    add_index :mentions, [ :source_type, :source_id, :member_id ], unique: true
    add_index :mentions, [ :member_id, :created_at ]
  end
end
