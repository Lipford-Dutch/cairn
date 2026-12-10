# A trashed card or to-do has no place. One moved or reopened from the trash
# was given one, which no reorder clears, so its column or list could no
# longer be changed (the unique index on parent and position).
class ClearPositionsOfTrashedCardsAndTodos < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE cards SET position = NULL WHERE trashed_at IS NOT NULL AND position IS NOT NULL"
    execute "UPDATE todos SET position = NULL WHERE trashed_at IS NOT NULL AND position IS NOT NULL"
  end

  def down
  end
end
