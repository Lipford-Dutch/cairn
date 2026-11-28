require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @quinn = members(:other)
  end

  test "start makes the creator its first member" do
    project = Project.start(by: @quinn, name: "  New   Thing ", description: "  ")
    assert project.persisted?
    assert_equal "New Thing", project.name
    assert_nil project.description
    assert_equal [ @quinn ], project.members
    assert_equal "member", project.memberships.first.role
  end

  test "start returns errors for a bad name and saves nothing" do
    assert_no_difference([ "Project.count", "Membership.count" ]) do
      project = Project.start(by: @quinn, name: "")
      assert project.errors.key?(:name)
    end
    assert Project.start(by: @quinn, name: "x" * 101).errors.key?(:name)
    assert Project.start(by: @quinn, name: "ok", description: "x" * 2001).errors.key?(:description)
  end

  test "a removed member cannot start a project" do
    assert_raises(NotAllowed) { Project.start(by: members(:removed), name: "No") }
  end

  test "there is no limit on projects" do
    assert_difference("Project.count", 30) { 30.times { |i| Project.start(by: @pat, name: "P#{i}") } }
  end

  test "revise renames and describes, only for someone who may change it" do
    assert projects(:alpha).revise(by: @pat, name: "Alpha Two", description: "New words")
    assert_equal "Alpha Two", projects(:alpha).reload.name
    assert_not projects(:alpha).revise(by: @pat, name: "", description: nil)
    assert_raises(NotAllowed) { projects(:alpha).revise(by: @quinn, name: "Taken", description: nil) }
  end

  test "archive and restore" do
    project = projects(:alpha)
    project.archive!(by: @pat)
    assert project.archived?
    assert_includes Project.archived, project
    assert_not_includes Project.active, project

    assert_raises(NotAllowed) { project.archive!(by: @pat) }
    assert_raises(NotAllowed) { project.restore!(by: @quinn) }
    project.restore!(by: @pat)
    assert_not project.reload.archived?
  end

  test "an archived project is read-only" do
    project = projects(:archived)
    assert_raises(NotAllowed) { project.revise(by: @pat, name: "Changed", description: nil) }
    assert_raises(NotAllowed) { project.add_member!(@quinn, by: @pat) }
    assert_raises(NotAllowed) { project.remove_member!(@pat, by: @pat) }
    assert_equal "Old Job", project.reload.name
  end

  test "members are added and removed by someone on the project" do
    project = projects(:alpha)
    project.add_member!(@quinn, by: @pat)
    assert_includes project.members, @quinn
    assert_no_difference("Membership.count") { project.add_member!(@quinn, by: @pat) }
    assert_not_includes project.addable_members(by: members(:owner)), @quinn

    project.remove_member!(@quinn, by: @pat)
    assert_not_includes project.reload.members, @quinn
  end

  test "someone off the project cannot change who is on it, and removed members cannot be added" do
    assert_raises(NotAllowed) { projects(:alpha).add_member!(@quinn, by: @quinn) }
    assert_raises(NotAllowed) { projects(:alpha).remove_member!(@pat, by: @quinn) }
    assert_raises(NotAllowed) { projects(:beta).add_member!(members(:removed), by: @quinn) }
    assert_not_includes projects(:alpha).addable_members(by: members(:owner)), members(:removed)
  end

  test "pins are personal and need sight of the project" do
    projects(:alpha).pin!(by: @pat)
    assert projects(:alpha).pinned_by?(@pat)
    assert_not projects(:alpha).pinned_by?(members(:owner))
    assert_no_difference("Pin.count") { projects(:alpha).pin!(by: @pat) }
    assert_raises(NotAllowed) { projects(:beta).pin!(by: @pat) }

    projects(:alpha).unpin!(by: @pat)
    assert_not projects(:alpha).pinned_by?(@pat)
  end

  test "a membership carries a role, and a member is on a project once" do
    membership = memberships(:pat_on_alpha)
    assert membership.member?
    assert_not Membership.new(project: projects(:alpha), member: @pat).valid?
    assert_not Membership.new(project: projects(:beta), member: @pat, role: "boss").valid?
  end
end
