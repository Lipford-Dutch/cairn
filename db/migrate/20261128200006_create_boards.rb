# Boards, their columns, cards and the steps inside cards (M3). Order within a
# column, board or card is a whole-number position; see docs/PLAN.md section 5.
class CreateBoards < ActiveRecord::Migration[8.1]
  def change
    create_table :boards do |t|
      t.references :project, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :name, null: false
      t.timestamps
    end

    create_table :columns do |t|
      t.references :board, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :position, null: false
      t.timestamps
      t.index [ :board_id, :position ], unique: true
    end

    create_table :cards do |t|
      t.references :board, null: false, foreign_key: true
      t.references :column, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.date :due_on
      t.integer :position # nil while archived
      t.datetime :archived_at
      t.timestamps
      t.index [ :column_id, :position ], unique: true
    end

    create_table :card_assignments do |t|
      t.references :card, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.timestamps
      t.index [ :card_id, :member_id ], unique: true
    end

    create_table :steps do |t|
      t.references :card, null: false, foreign_key: true
      t.references :assignee, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.integer :position, null: false
      t.date :due_on
      t.datetime :completed_at
      t.timestamps
      t.index [ :card_id, :position ], unique: true
    end
  end
end
