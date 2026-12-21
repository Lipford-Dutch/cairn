class AddCommentIdToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :events, :comment_id, :integer
    add_index :events, :comment_id
  end
end
