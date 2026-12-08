# Client access (v0.4, PLAN row 17): a client on a project sees only the items
# shown to clients. Hidden unless a team member shows it.
class AddVisibleToClients < ActiveRecord::Migration[8.1]
  def change
    %i[ cards todo_lists messages notes ].each do |table|
      add_column table, :visible_to_clients, :boolean, null: false, default: false
    end
  end
end
