# The in-app inbox (v0.2): a notification is unread until its member opens it
# or marks it read.
class AddReadAtToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_column :notifications, :read_at, :datetime
    add_index :notifications, %i[ member_id read_at ]
  end
end
