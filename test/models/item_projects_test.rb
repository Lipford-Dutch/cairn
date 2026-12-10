require "test_helper"

class ItemProjectsTest < ActiveSupport::TestCase
  test "a kind it has no path for is skipped, not an error" do
    records = [ members(:person), nil, cards(:frame_walls), check_ins(:weekly_alpha) ]
    assert_equal records, ItemProjects.preload(records)
    assert cards(:frame_walls).association(:board).loaded?
  end
end
