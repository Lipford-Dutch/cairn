require "test_helper"

class DueDateTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @card = cards(:frame_walls)
    @todo = todos(:nails)
    @step = steps(:studs)
  end

  test "refuses years before 2000 or after 2100 on cards, to-dos and steps" do
    [ @card, @todo, @step ].each do |record|
      %w[ 0002-12-24 1999-12-31 2101-01-01 ].each do |bad|
        record.due_on = bad
        assert_not record.valid?, "#{record.class} should reject #{bad}"
        assert_includes record.errors[:due_on], "must have a year between 2000 and 2100"
      end

      %w[ 2000-01-01 2026-12-24 2100-12-31 ].each do |good|
        record.due_on = good
        assert record.valid?, "#{record.class} should accept #{good}: #{record.errors.full_messages}"
      end
    end
  end
end
