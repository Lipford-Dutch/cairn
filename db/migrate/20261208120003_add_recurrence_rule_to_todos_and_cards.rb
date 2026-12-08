class AddRecurrenceRuleToTodosAndCards < ActiveRecord::Migration[8.1]
  def change
    add_column :todos, :recurrence_rule, :string, null: false, default: "none"
    add_column :cards, :recurrence_rule, :string, null: false, default: "none"
  end
end
