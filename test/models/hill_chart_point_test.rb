require "test_helper"

class HillChartPointTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @list = todo_lists(:punch)
    @board = boards(:alpha_board)
  end

  test "placing a list makes its point and a move keeps the old position as a snapshot" do
    point = HillChartPoint.place(trackable: @list, by: @pat, position: 30)
    assert point.persisted?
    assert_equal 30, point.position
    assert point.uphill?
    assert_nil point.previous_position

    HillChartPoint.place(trackable: @list, by: @pat, position: 70)
    point.reload
    assert_equal 70, point.position
    assert_not point.uphill?
    assert_equal 30, point.previous_position
    assert_equal 1, point.snapshots.count
    assert_equal @pat, point.snapshots.first.recorded_by
  end

  test "one point per list or board, clamped to the hill, with a palette color" do
    HillChartPoint.place(trackable: @board, by: @pat, position: 150)
    point = HillChartPoint.place(trackable: @board, by: @pat, position: -5, color: "cobalt")
    assert_equal 1, HillChartPoint.where(trackable: @board).count
    assert_equal 0, point.position
    assert_equal "cobalt", point.color

    point = HillChartPoint.place(trackable: @board, by: @pat, position: 10, color: "neon")
    assert_includes point.errors[:color], "is not included in the list"
  end

  test "only those who may change the project move points" do
    assert_raises(NotAllowed) { HillChartPoint.place(trackable: boards(:beta_board), by: @pat, position: 40) }
    assert_raises(NotAllowed) { HillChartPoint.place(trackable: boards(:archived_board), by: @pat, position: 40) }
  end

  test "the chart lists every active list and board, unplaced ones at the start" do
    chart = HillChart.new(projects(:alpha))
    keys = chart.entries.map(&:key)
    assert_includes keys, "todo_list-#{@list.id}"
    assert_includes keys, "board-#{@board.id}"
    assert_equal 0, chart.entries.find { |entry| entry.key == "board-#{@board.id}" }.position
    assert_raises(ActiveRecord::RecordNotFound) { chart.find_trackable("board-#{boards(:beta_board).id}") }
    assert_raises(ActiveRecord::RecordNotFound) { chart.find_trackable("project-#{projects(:alpha).id}") }
    assert_operator HillChart.y_for(50), :<, HillChart.y_for(0)
  end
end
