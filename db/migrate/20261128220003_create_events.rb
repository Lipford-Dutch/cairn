# One line of a project's activity feed (M7): who did what to which item.
# Written by the models as things change; see docs/PLAN.md section 5.
class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.references :project, null: false, foreign_key: true, index: false
      t.references :actor, foreign_key: { to_table: :members }
      t.references :eventable, polymorphic: true, null: false
      t.string :action, null: false
      t.string :detail
      t.datetime :created_at, null: false
    end
    add_index :events, [ :project_id, :id ]
  end
end
