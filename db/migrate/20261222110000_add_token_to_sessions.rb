# What a new session's cookie holds, in place of its row number: a restore puts
# the numbering back, so a number can be given out twice, a token cannot.
# Sessions from before have none and are still found by number.
class AddTokenToSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :sessions, :token, :string
    add_index :sessions, :token, unique: true
  end
end
