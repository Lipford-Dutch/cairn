# A client-only account (a client somewhere and on no team) stays one until
# the install's owner puts them on a team, even after leaving every project.
# Marks the people who are client-only today.
class AddClientAccountToMembers < ActiveRecord::Migration[8.1]
  def up
    add_column :members, :client_account, :boolean, default: false, null: false

    execute <<~SQL
      UPDATE members SET client_account = 1
      WHERE kind = 'person' AND owner = 0
        AND id IN (SELECT member_id FROM memberships WHERE role = 'client')
        AND id NOT IN (SELECT member_id FROM memberships WHERE role = 'member')
    SQL
  end

  def down
    remove_column :members, :client_account
  end
end
