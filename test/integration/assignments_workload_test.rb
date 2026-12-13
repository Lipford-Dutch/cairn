require "test_helper"

# Mine cross-project workload view (v0.5.0): grouping by due date and filtering
# to a teammate or agent in shared projects.
class AssignmentsWorkloadTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @quinn = members(:other)
    sign_in_as @pat
  end

  test "grouping by due date renders Overdue, Today, This week, Later and No due date with project names" do
    today = Date.current
    todos(:paint).update!(due_on: today - 1.day)
    cards(:pour_footing).update!(due_on: today)
    steps(:studs).update!(due_on: today + 3.days)
    later = columns(:alpha_todo).add_card(by: @pat, title: "Order windows")
    assert later.revise(by: @pat, due_on: today + 14.days, assignee_ids: [ @pat.id ])
    undated = columns(:alpha_todo).add_card(by: @pat, title: "Clean shed")
    assert undated.revise(by: @pat, assignee_ids: [ @pat.id ])

    get assignments_path(group: "due")
    assert_response :success
    assert_select ".segmented__option--active", text: "By due date"
    assert_select "#assignments_due_overdue .assignment", text: /Paint the door/
    assert_select "#assignments_due_today .assignment", text: /Pour the footing/
    assert_select "#assignments_due_this_week .assignment", text: /Cut the studs/
    assert_select "#assignments_due_later .assignment", text: /Order windows/
    assert_select "#assignments_due_undated .assignment", text: /Clean shed/
    assert_select "#assignments_due_today .list__meta", text: /Alpha Build · Build Board · Doing/
  end

  test "filtering to a teammate shows only their work in shared projects and preserves group toggle" do
    Membership.create!(project: projects(:beta), member: @sam)
    assert cards(:pour_footing).revise(by: @pat, assignee_ids: [ @sam.id ])
    assert cards(:beta_card).revise(by: @quinn, assignee_ids: [ @sam.id ])

    get assignments_path(member_id: @sam.id, group: "due")
    assert_response :success
    assert_select "h1", text: "Sam Teammate’s assignments"
    assert_select ".assignment", text: /Pour the footing/
    assert_no_match(/Beta Secret|Secret Board|#{Regexp.escape(cards(:beta_card).title)}/, response.body)
    assert_select "a.segmented__option[href=?]", assignments_path(member_id: @sam.id), text: "By project"
  end

  test "filtering to an agent shows its agent label and assigned work" do
    agent = members(:pats_agent)
    Membership.create!(project: projects(:alpha), member: agent)
    assert cards(:frame_walls).revise(by: @pat, assignee_ids: [ agent.id ])

    get assignments_path(member_id: agent.id)
    assert_response :success
    assert_select "h1", text: "Builder Bot · Pat Person’s assignments"
    assert_select ".assignment", text: /Frame the walls/
  end

  test "an unshared or removed member_id falls back to your own assignments without leaking" do
    assert cards(:beta_card).revise(by: @quinn, assignee_ids: [ @quinn.id ])

    [ @quinn.id, members(:removed).id, "not-an-id" ].each do |member_id|
      get assignments_path(member_id: member_id)
      assert_response :success
      assert_select "h1", text: "My assignments"
      assert_no_match(/Quinn Other|Rory Removed|Beta Secret/, response.body)
    end
  end

  test "a client-only account sees no teammate filter and cannot view a team member's workload" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: projects(:alpha), member: client, role: "client")
    sign_in_as client

    get assignments_path(member_id: @pat.id)
    assert_response :success
    assert_select "h1", text: "My assignments"
    assert_select ".assignments-filter", count: 0
    assert_no_match(/Pour the footing|Paint the door/, response.body)
  end
end
