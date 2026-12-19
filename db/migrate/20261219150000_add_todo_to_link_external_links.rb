# Link v1, cairn <-> techat profile (SPEC §12): a to-do made with "Send to
# Cairn…" keeps the chat message it came from as a team-only link, as a card does.
class AddTodoToLinkExternalLinks < ActiveRecord::Migration[8.1]
  def change
    add_reference :link_external_links, :todo, foreign_key: { on_delete: :cascade }, null: true
    remove_index :link_external_links, name: "index_link_external_links_uniqueness"
    add_index :link_external_links, [ :link_connection_id, :project_id, :card_id, :todo_id, :remote_type, :remote_id ],
      unique: true, name: "index_link_external_links_uniqueness"
  end
end
