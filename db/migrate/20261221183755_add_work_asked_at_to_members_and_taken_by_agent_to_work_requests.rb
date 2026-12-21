# An agent that pulls its own work (next_work) is shown as such: when it last
# asked, and which queued work it took itself rather than a connector.
class AddWorkAskedAtToMembersAndTakenByAgentToWorkRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :work_asked_at, :datetime
    add_column :work_requests, :taken_by_agent, :boolean, default: false, null: false
  end
end
