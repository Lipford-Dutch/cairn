require "test_helper"

class ProjectFolderTest < ActiveSupport::TestCase
  setup do
    @pat, @quinn, @owner = members(:person), members(:other), members(:owner)
    @alpha, @beta = projects(:alpha), projects(:beta)
  end

  test "a person makes a folder and files a project they may change" do
    folder = ProjectFolder.make(by: @pat, name: "  Client   work ")
    assert folder.persisted?
    assert_equal "Client work", folder.name

    @alpha.file_in(folder, by: @pat)
    assert_equal folder, @alpha.reload.project_folder
  end

  test "a name is needed and kept short" do
    assert_not ProjectFolder.make(by: @pat, name: " ").persisted?
    assert_not ProjectFolder.make(by: @pat, name: "x" * 81).persisted?
  end

  test "an agent makes no folder" do
    assert_raises(NotAllowed) { ProjectFolder.make(by: members(:pats_agent), name: "Bots") }
  end

  test "only its maker or the install's owner renames or deletes a folder" do
    folder = ProjectFolder.make(by: @pat, name: "Pat's")
    assert_raises(NotAllowed) { folder.rename(by: @quinn, name: "Mine now") }
    assert_raises(NotAllowed) { folder.remove(by: @quinn) }
    assert folder.rename(by: @owner, name: "Owner's")
    assert_equal "Owner's", folder.reload.name
  end

  test "deleting a folder keeps its projects, out of any folder" do
    folder = ProjectFolder.make(by: @pat, name: "Gone soon")
    @alpha.file_in(folder, by: @pat)
    folder.remove(by: @pat)

    assert ProjectFolder.where(id: folder.id).none?
    assert_nil @alpha.reload.project_folder_id
  end

  test "a project someone cannot change is not filed by them" do
    folder = ProjectFolder.make(by: @pat, name: "Pat's")
    assert_raises(NotAllowed) { @beta.file_in(folder, by: @pat) }
    assert_raises(NotAllowed) { projects(:archived).file_in(folder, by: @pat) }
  end

  test "folders shown are those holding a project you see, and your own" do
    quinns = ProjectFolder.make(by: @quinn, name: "Quinn's")
    @beta.file_in(quinns, by: @quinn)
    pats = ProjectFolder.make(by: @pat, name: "Pat's")

    assert_equal [ pats ], Access.new(@pat).folders.to_a
    assert_includes Access.new(@owner).folders, quinns
    assert_empty Access.new(members(:removed)).folders
  end

  test "revise moves a project to a folder you see, and out with a blank" do
    folder = ProjectFolder.make(by: @pat, name: "Pat's")
    assert @alpha.revise(by: @pat, project_folder_id: folder.id.to_s)
    assert_equal folder.id, @alpha.reload.project_folder_id
    assert @alpha.revise(by: @pat, project_folder_id: "")
    assert_nil @alpha.reload.project_folder_id

    hidden = ProjectFolder.make(by: @quinn, name: "Quinn's")
    assert_raises(ActiveRecord::RecordNotFound) { @alpha.revise(by: @pat, project_folder_id: hidden.id) }
  end
end
