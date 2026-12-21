class ClearPositionOnTrashedTodos < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE todos SET position = NULL WHERE trashed_at IS NOT NULL AND position IS NOT NULL"
  end

  def down
    # Positions of trashed to-dos cannot be reconstructed and should remain nil.
  end
end
