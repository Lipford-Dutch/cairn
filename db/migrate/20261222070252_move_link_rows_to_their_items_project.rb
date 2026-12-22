# A card or to-do sent from a connected chat and moved to another project
# before #109 left its "Sent from" row on the old project. Puts each such row
# on the project its item is in now. Rows already right are not touched, so
# running it again changes nothing.
class MoveLinkRowsToTheirItemsProject < ActiveRecord::Migration[8.1]
  CURRENT = {
    "card_id" => "SELECT boards.project_id FROM cards JOIN boards ON boards.id = cards.board_id WHERE cards.id = link_external_links.card_id",
    "todo_id" => "SELECT todo_lists.project_id FROM todos JOIN todo_lists ON todo_lists.id = todos.todo_list_id WHERE todos.id = link_external_links.todo_id"
  }.freeze

  def up
    CURRENT.each do |column, project|
      execute <<~SQL
        UPDATE link_external_links SET project_id = (#{project})
        WHERE #{column} IS NOT NULL AND project_id <> (#{project})
      SQL
    end
  end

  def down
    # Which project a row was wrongly on is not kept, and nothing needs it.
  end
end
