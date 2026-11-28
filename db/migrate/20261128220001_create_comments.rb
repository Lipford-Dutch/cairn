class CreateComments < ActiveRecord::Migration[8.1]
  def change
    create_table :comments do |t|
      t.references :commentable, polymorphic: true, null: false, index: false
      t.references :author, null: false, foreign_key: { to_table: :members }
      t.datetime :edited_at
      t.timestamps
    end
    add_index :comments, [ :commentable_type, :commentable_id, :created_at ], name: "index_comments_on_commentable_and_created_at"
  end
end
