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

  # A date saved before the range rule must not block every other edit.
  test "an out-of-range date already saved does not stop other changes" do
    [ @card, @todo, @step ].each do |record|
      record.update_columns(due_on: Date.new(202, 12, 18))
      record.reload

      record.title = "#{record.title} again"
      assert record.valid?, "#{record.class} should still save: #{record.errors.full_messages}"

      record.due_on = "0202-12-19"
      assert_not record.valid?, "#{record.class} should refuse a new out-of-range date"

      record.due_on = "2026-12-24"
      assert record.valid?
    end
  end
end
