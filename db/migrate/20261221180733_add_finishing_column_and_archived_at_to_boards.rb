class AddFinishingColumnAndArchivedAtToBoards < ActiveRecord::Migration[8.1]
  def change
    add_reference :boards, :finishing_column, foreign_key: { to_table: :columns, on_delete: :nullify }
    add_column :boards, :archived_at, :datetime
    add_index :boards, :archived_at
  end
end
