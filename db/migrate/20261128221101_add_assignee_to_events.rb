# The member an "assigned" event gave the item to (M10), so notifications are
# driven from events like everything else in the feed.
class AddAssigneeToEvents < ActiveRecord::Migration[8.1]
  def change
    add_reference :events, :assignee, foreign_key: { to_table: :members }
  end
end
