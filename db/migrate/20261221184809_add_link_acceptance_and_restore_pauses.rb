# A link a connected app made from its side waits for Cairn's team to accept
# it (pending); a webhook paused by a restore says so; and an activity line
# for something a connected chat sent names the chat ("via Techat"). Existing
# rows keep their meaning: links already made stay accepted, nothing is
# marked paused by a restore, and old events name no chat.
class AddLinkAcceptanceAndRestorePauses < ActiveRecord::Migration[8.1]
  def change
    add_column :link_external_links, :pending, :boolean, default: false, null: false
    # Restoring an older backup adds it first (Cairn::Restore).
    add_column :webhooks, :paused_by_restore_at, :datetime, if_not_exists: true
    add_column :events, :link_connection_id, :integer
  end
end
