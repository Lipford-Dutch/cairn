require "test_helper"
require Rails.root.join(Dir["db/migrate/*_move_link_rows_to_their_items_project.rb"].sole).to_s

# The data migration that puts "Sent from" rows left behind by a move before
# #109 on the project their card or to-do is in now.
class Link::LinkRowsRepairTest < ActiveSupport::TestCase
  setup do
    @connection, = techat_connection
    @alpha, @beta = projects(:alpha), projects(:beta)
    @room = link_room(@connection, @alpha)
  end

  def row(id, **item)
    @connection.external_links.create!(remote_app: "techat", remote_type: "message", remote_id: id,
      remote_url: "#{TECHAT_ORIGIN}/rooms/14/messages/#{id}", title: "Safari thread", **item)
  end

  def repair
    ActiveRecord::Migration.suppress_messages { MoveLinkRowsToTheirItemsProject.new.up }
  end

  test "each misplaced row goes to its item's project, the rest stay, and a second run changes nothing" do
    card_row = row("msg_1", project: @alpha, card: cards(:frame_walls))
    todo_row = row("msg_2", project: @alpha, todo: todos(:nails))
    right = row("msg_3", project: @beta, card: cards(:beta_card))
    [ card_row, todo_row ].each { |link| link.update_columns(project_id: @beta.id) }
    assert_not card_row.reload.valid?

    2.times do
      repair
      assert_equal [ @alpha.id, @alpha.id, @beta.id, @alpha.id ], [ card_row, todo_row, right, @room ].map { |link| link.reload.project_id }
    end
    assert_predicate card_row, :valid?
    assert_no_changes(-> { Link::ExternalLink.order(:id).map(&:attributes) }) { repair }
  end
end
