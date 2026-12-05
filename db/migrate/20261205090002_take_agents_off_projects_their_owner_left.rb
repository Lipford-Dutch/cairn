class TakeAgentsOffProjectsTheirOwnerLeft < ActiveRecord::Migration[8.1]
  # An agent is on a project only while its owner is (the install's owner is
  # on every project). Before this rule, taking a person off a project left
  # their agents on it; take those agents off now. Access refuses them
  # anyway, and their unfinished work is cancelled when next rechecked.
  def up
    execute <<~SQL.squish
      DELETE FROM memberships
      WHERE member_id IN (
        SELECT agents.id FROM members AS agents JOIN members AS owners ON owners.id = agents.owned_by_id
        WHERE agents.kind = 'agent' AND owners.owner = 0)
      AND NOT EXISTS (
        SELECT 1 FROM memberships AS owner_on JOIN members AS agents ON agents.owned_by_id = owner_on.member_id
        WHERE agents.id = memberships.member_id AND owner_on.project_id = memberships.project_id)
    SQL
  end

  def down
    # The memberships taken off are not put back.
  end
end
