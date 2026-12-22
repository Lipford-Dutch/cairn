# The other card of a "blocked" or "unblocked" event, so a reader who may not
# see that card is not shown the event (Event#seen_by?).
class AddBlockerToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :events, :blocker_id, :integer
    add_index :events, :blocker_id
  end
end
