class AddAgentsToMembers < ActiveRecord::Migration[8.1]
  def change
    # The person an agent belongs to; empty for a person.
    add_reference :members, :owned_by, foreign_key: { to_table: :members }
  end
end
