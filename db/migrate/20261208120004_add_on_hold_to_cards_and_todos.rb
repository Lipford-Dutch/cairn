class AddOnHoldToCardsAndTodos < ActiveRecord::Migration[8.1]
  def change
    add_column :cards, :on_hold, :boolean, null: false, default: false
    add_column :cards, :on_hold_reason, :string
    add_column :todos, :on_hold, :boolean, null: false, default: false
    add_column :todos, :on_hold_reason, :string
  end
end
