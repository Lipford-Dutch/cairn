# An optional priority on a card: urgent, high, normal or low; null when
# nobody set one. Stored as a small integer so urgent sorts first.
class AddPriorityToCards < ActiveRecord::Migration[8.1]
  def change
    add_column :cards, :priority, :integer
  end
end
