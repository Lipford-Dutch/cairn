require "test_helper"

class BoardTest < ActiveSupport::TestCase
  require "turbo/broadcastable/test_helper"
  include Turbo::Broadcastable::TestHelper

  setup do
    @pat = members(:person)
    @board = boards(:alpha_board)
  end

  test "start makes a board with To do, Doing and Done" do
    board = Board.start(project: projects(:alpha), by: @pat, name: "  Site   work ")
    assert board.persisted?
    assert_equal "Site work", board.name
    assert_equal [ [ "To do", 0 ], [ "Doing", 1 ], [ "Done", 2 ] ], board.columns.pluck(:name, :position)
  end

  test "start returns errors for a bad name and saves nothing" do
    assert_no_difference([ "Board.count", "Column.count" ]) do
      assert Board.start(project: projects(:alpha), by: @pat, name: " ").errors.key?(:name)
    end
  end

  test "only someone who may change the project starts or renames a board" do
    assert_raises(NotAllowed) { Board.start(project: projects(:beta), by: @pat, name: "Mine") }
    assert_raises(NotAllowed) { Board.start(project: projects(:archived), by: @pat, name: "Mine") }
    assert_raises(NotAllowed) { @board.rename(by: members(:other), name: "Taken") }
    assert_raises(NotAllowed) { boards(:archived_board).rename(by: @pat, name: "New") }
    assert @board.rename(by: @pat, name: "Framing")
    assert_equal "Framing", @board.reload.name
  end

  test "add_column puts it last" do
    column = @board.add_column(by: @pat, name: "Inspected")
    assert_equal 3, column.position
    assert_not @board.add_column(by: @pat, name: "").persisted?
  end

  test "a change is broadcast to the board once it is saved, not before" do
    Board.transaction do
      columns(:alpha_todo).add_card(by: @pat, title: "Order lumber")
      assert_no_turbo_stream_broadcasts @board
    end
    assert_turbo_stream_broadcasts @board, count: 1
    assert_match "refresh", capture_turbo_stream_broadcasts(@board).first.to_s
  end

  test "columns_for_display loads cards, assignees, steps, labels and votes in a fixed number of queries" do
    queries = count_queries do
      @board.columns_for_display.each do |c|
        c.active_cards.each do |card|
          card.progress && card.assignees.to_a && card.labels.to_a && card.vote
        end
      end
    end
    assert_operator queries, :<=, 9
  end

  private
    def count_queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end
end
