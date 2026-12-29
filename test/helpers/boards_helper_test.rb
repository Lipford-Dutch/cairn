require "test_helper"

class BoardsHelperTest < ActionView::TestCase
  test "a board in a list is colored by its finishing column, not by which column is last" do
    board, pat = boards(:alpha_board), members(:person)
    board.add_column(by: pat, name: "Parked")
    assert_equal [ :waiting, :in_progress, :finished, :in_progress ], stages(board), "the column named Done"

    assert board.revise(by: pat, finishing_column_id: board.columns.find_by!(name: "Doing").id)
    assert_equal [ :waiting, :finished, :in_progress, :in_progress ], stages(board), "the one chosen"
  end

  private
    def stages(board)
      board_column_distribution(Board.find(board.id)).map { |column| column[:stage] }
    end
end
