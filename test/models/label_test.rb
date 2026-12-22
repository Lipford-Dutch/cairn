require "test_helper"

class LabelTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @other = members(:other)
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @card = cards(:frame_walls)
  end

  test "creates, updates, and deletes project labels with curated colors" do
    label = Label.create_for(project: @alpha, by: @pat, name: "  Launch  ", color: "pine")
    assert label.persisted?
    assert_equal "Launch", label.name
    assert_equal "pine", label.color

    duplicate = Label.create_for(project: @alpha, by: @pat, name: "launch", color: "coral")
    assert_not duplicate.persisted?

    bad_color = Label.create_for(project: @alpha, by: @pat, name: "Neon", color: "hotpink")
    assert_not bad_color.persisted?

    assert label.revise(by: @pat, name: "Release", color: "cobalt")
    assert_equal [ "Release", "cobalt" ], [ label.reload.name, label.color ]

    label.remove(by: @pat)
    assert_not Label.exists?(label.id)
  end

  test "attaches and detaches labels on a card and refuses cross-project labels" do
    alpha_label = Label.create_for(project: @alpha, by: @pat, name: "Urgent", color: "coral")
    beta_label = Label.create_for(project: @beta, by: members(:owner), name: "Beta Only", color: "plum")

    assert @card.add_label(alpha_label, by: @pat).persisted?
    assert_includes @card.reload.labels, alpha_label

    cross = @card.add_label(beta_label, by: @pat)
    assert_not cross.persisted?
    assert cross.errors.key?(:label)

    assert_raises(NotAllowed) { @card.add_label(alpha_label, by: @other) }
    assert_raises(NotAllowed) { Label.create_for(project: projects(:archived), by: @pat, name: "Nope", color: "stone") }

    assert @card.remove_label(alpha_label, by: @pat)
    assert_not_includes @card.reload.labels, alpha_label
  end

  test "Agent API shapes expose labels on cards and card tiles" do
    label = Label.create_for(project: @alpha, by: @pat, name: "Design", color: "amber")
    @card.add_label(label, by: @pat)

    expected = [ { id: label.id, name: "Design", color: "amber" } ]
    assert_equal expected, Cairn::AgentApi::Shapes.card(@card.reload, access: Access.new(@pat))[:labels]
    assert_equal expected, Cairn::AgentApi::Shapes.card_tile(@card.reload)[:labels]
  end
end
