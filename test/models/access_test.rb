require "test_helper"

class AccessTest < ActiveSupport::TestCase
  # Stands in for a later record (a board, a card) that belongs to a project.
  Item = Struct.new(:project)

  setup do
    @pat = Access.new(members(:person))
    @owner = Access.new(members(:owner))
  end

  test "a member sees and changes a project they are on" do
    assert @pat.see?(projects(:alpha))
    assert @pat.change?(projects(:alpha))
  end

  test "a member cannot see or change a project they are not on" do
    assert_not @pat.see?(projects(:beta))
    assert_not @pat.change?(projects(:beta))
    assert_raises(NotAllowed) { @pat.see!(projects(:beta)) }
    assert_raises(NotAllowed) { @pat.change!(projects(:beta)) }
  end

  test "the install's owner sees and changes every project without being on it" do
    assert @owner.see?(projects(:beta))
    assert @owner.change?(projects(:beta))
    assert_equal Project.count, @owner.projects.count
  end

  test "projects is the scope of what a member can see" do
    assert_equal [ projects(:alpha), projects(:archived) ].sort, @pat.projects.to_a.sort
    assert_raises(ActiveRecord::RecordNotFound) { @pat.projects.find(projects(:beta).id) }
  end

  test "an archived project can be seen and restored but not changed" do
    assert @pat.see?(projects(:archived))
    assert_not @pat.change?(projects(:archived))
    assert @pat.restore?(projects(:archived))
    assert_not @pat.restore?(projects(:alpha))
    assert_not Access.new(members(:other)).restore?(projects(:archived))
  end

  test "a record inside a project follows its project" do
    assert @pat.see?(Item.new(projects(:alpha)))
    assert @pat.change?(Item.new(projects(:alpha)))
    assert_not @pat.see?(Item.new(projects(:beta)))
    assert_not @pat.change?(Item.new(projects(:archived)))
  end

  test "a removed member, or no member, has no access even with a membership" do
    removed = Access.new(members(:removed))
    assert_not removed.see?(projects(:alpha))
    assert_not removed.change?(projects(:alpha))
    assert_not removed.create_project?
    assert_empty removed.projects

    nobody = Access.new(nil)
    assert_not nobody.see?(projects(:alpha))
    assert_empty nobody.projects
  end

  test "an unsaved project or a missing record is never visible" do
    assert_not @owner.see?(Project.new)
    assert_not @owner.see?(nil)
    assert_not @owner.see?(Item.new(nil))
  end

  test "any active member may start a project" do
    assert @pat.create_project?
  end

  test "a draft is seen and changed by its author alone, not even the owner" do
    sam = Access.new(members(:teammate))
    [ messages(:pats_draft), notes(:pats_draft_note) ].each do |draft|
      assert @pat.see?(draft)
      assert @pat.change?(draft)
      [ sam, @owner ].each do |access|
        assert_not access.see?(draft)
        assert_not access.change?(draft)
      end
    end
    assert sam.see?(messages(:kickoff))
    assert sam.change?(messages(:kickoff))
  end

  test "readable narrows messages and notes to what the member may see" do
    alpha = projects(:alpha)
    assert_includes @pat.readable(alpha.messages), messages(:pats_draft)
    assert_not_includes Access.new(members(:teammate)).readable(alpha.messages), messages(:pats_draft)
    assert_not_includes @owner.readable(alpha.notes), notes(:pats_draft_note)
    assert_includes @owner.readable(alpha.notes), notes(:spec)
    assert_empty Access.new(members(:removed)).readable(alpha.messages)
  end
end
