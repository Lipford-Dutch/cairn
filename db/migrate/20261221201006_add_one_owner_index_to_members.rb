# One owner at a time, kept by the database: a second row with owner set is
# refused, so two handovers racing each other cannot leave two owners.
# Every install has exactly one owner (or none before first run), so this
# adds cleanly to existing data.
class AddOneOwnerIndexToMembers < ActiveRecord::Migration[8.1]
  def change
    add_index :members, :owner, unique: true, where: "owner = 1", name: "index_members_on_one_owner"
  end
end
