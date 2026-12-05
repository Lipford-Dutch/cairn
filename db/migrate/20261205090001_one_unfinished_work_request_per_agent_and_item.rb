class OneUnfinishedWorkRequestPerAgentAndItem < ActiveRecord::Migration[8.1]
  UNFINISHED = "status IN ('queued', 'started')".freeze

  # An agent works on an item once at a time. Two people starting it at the
  # same moment could each queue a request, so the database now refuses the
  # second (WorkRequest.ask turns that into WorkRequest::Conflict). Requests
  # doubled before this are cancelled first, keeping the oldest of each.
  def up
    execute <<~SQL.squish
      UPDATE work_requests
      SET status = 'cancelled', reason = 'it was a second request for the same work', ended_at = CURRENT_TIMESTAMP,
        updated_at = CURRENT_TIMESTAMP
      WHERE #{UNFINISHED} AND EXISTS (
        SELECT 1 FROM work_requests AS older
        WHERE older.item_type = work_requests.item_type AND older.item_id = work_requests.item_id
          AND older.agent_id = work_requests.agent_id AND older.#{UNFINISHED} AND older.id < work_requests.id)
    SQL
    add_index :work_requests, [ :item_type, :item_id, :agent_id ], unique: true, where: UNFINISHED,
      name: "index_work_requests_one_unfinished"
  end

  def down
    remove_index :work_requests, name: "index_work_requests_one_unfinished"
  end
end
