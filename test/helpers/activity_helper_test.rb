require "test_helper"

# How an assignment reads in the activity feed (M10).
class ActivityHelperTest < ActionView::TestCase
  include MembersHelper

  test "an assignment names who was given the card or the step" do
    pat, sam = members(:person), members(:teammate)
    cards(:frame_walls).revise(by: pat, assignee_ids: [ sam.id ])
    assert_dom_equal %(<strong>Pat Person</strong> assigned <a class="event__item" href="#{project_card_path(projects(:alpha), cards(:frame_walls))}">Frame the walls</a> to Sam Teammate),
      event_sentence(Event.where(action: "assigned").last)

    cards(:frame_walls).add_step(by: pat, title: "Brace", assignee_id: sam.id)
    assert_dom_equal %(<strong>Pat Person</strong> gave Sam Teammate the step “Brace” on <a class="event__item" href="#{project_card_path(projects(:alpha), cards(:frame_walls))}">Frame the walls</a>),
      event_sentence(Event.where(action: "assigned").last)
  end
end
