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

  test "of a trashed item only the title is shown, not a comment's words or a step's name" do
    pat, card = members(:person), cards(:frame_walls)
    card.comment(by: pat, body: "<p>Private words</p>")
    card.add_step(by: pat, title: "Brace", assignee_id: members(:teammate).id).complete!(by: pat)
    card.trash!(by: pat)
    lines = card.events.for_people.map { |event| strip_tags(event_sentence(event)) }.join("\n")

    assert_includes lines, "commented on Frame the walls (in trash)"
    assert_includes lines, "ticked a step on Frame the walls (in trash)"
    assert_includes lines, "gave Sam Teammate a step on Frame the walls (in trash)"
    assert_no_match(/Private words|Brace/, lines)

    commented = card.events.find_by!(action: "commented")
    assert_equal "Someone commented on Frame the walls (in trash)", strip_tags(event_sentence(commented, actor: nil)), "nor who did it, when the reader may not see them"
  end
end
