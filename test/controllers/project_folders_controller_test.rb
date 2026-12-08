require "test_helper"

class ProjectFoldersControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @pat, @alpha = members(:person), projects(:alpha)
    sign_in_as @pat
  end

  test "make a folder, move a project in, and open the folder" do
    post home_folders_path, params: { project_folder: { name: "Client work" } }
    folder = ProjectFolder.last
    assert_redirected_to projects_path(folder: folder.id)

    patch project_placement_path(@alpha), params: { project: { project_folder_id: folder.id } }
    assert_equal folder, @alpha.reload.project_folder

    get projects_path
    assert_select "##{dom_id(folder)} .folder-card__name", "Client work"
    assert_select "##{dom_id(folder)}", /1 project/
    assert_select "#projects ##{dom_id(@alpha)}", count: 0, message: "a filed project leaves the top list"

    get projects_path(folder: folder.id)
    assert_select ".breadcrumb a[href='#{projects_path}']", "Projects"
    assert_select "h1", "Client work"
    assert_select "##{dom_id(@alpha)}"
  end

  test "pinned projects stay pinned at the top, in a folder or not" do
    folder = ProjectFolder.make(by: @pat, name: "Folder")
    @alpha.file_in(folder, by: @pat)
    @alpha.pin!(by: @pat)

    get projects_path
    assert_select "#pinned-projects ##{dom_id(@alpha)}"
  end

  test "rename and delete a folder; its projects stay" do
    folder = ProjectFolder.make(by: @pat, name: "Old")
    @alpha.file_in(folder, by: @pat)

    patch home_folder_path(folder), params: { project_folder: { name: "New" } }
    assert_equal "New", folder.reload.name

    delete home_folder_path(folder)
    assert_redirected_to projects_path
    assert_nil @alpha.reload.project_folder_id
    assert Project.exists?(@alpha.id)
  end

  test "someone else's folder is not renamed or deleted by you" do
    folder = ProjectFolder.make(by: members(:teammate), name: "Sam's")
    @alpha.file_in(folder, by: members(:teammate))

    patch home_folder_path(folder), params: { project_folder: { name: "Mine" } }
    assert_response :forbidden
    delete home_folder_path(folder)
    assert_response :forbidden
    assert_equal "Sam's", folder.reload.name
  end

  test "a folder you cannot see is not found" do
    folder = ProjectFolder.make(by: members(:other), name: "Quinn's")
    projects(:beta).file_in(folder, by: members(:other))

    get projects_path(folder: folder.id)
    assert_response :not_found
    patch project_placement_path(@alpha), params: { project: { project_folder_id: folder.id } }
    assert_response :not_found

    get projects_path
    assert_select "body", text: /Quinn's/, count: 0
  end

  test "a project you are not on is not moved" do
    folder = ProjectFolder.make(by: @pat, name: "Pat's")
    patch project_placement_path(projects(:beta)), params: { project: { project_folder_id: folder.id } }
    assert_response :not_found
    assert_nil projects(:beta).reload.project_folder_id
  end

  test "move to a folder from the project's edit form, and back out" do
    folder = ProjectFolder.make(by: @pat, name: "Pat's")
    get edit_project_path(@alpha)
    assert_select "select[name='project[project_folder_id]'] option", text: "Pat's"

    patch project_path(@alpha), params: { project: { name: @alpha.name, project_folder_id: folder.id } }
    assert_equal folder.id, @alpha.reload.project_folder_id
    patch project_path(@alpha), params: { project: { project_folder_id: "" } }
    assert_nil @alpha.reload.project_folder_id
  end

  test "start a project inside a folder" do
    folder = ProjectFolder.make(by: @pat, name: "Pat's")
    get new_project_path(folder: folder.id)
    assert_select "select[name='project[project_folder_id]'] option[selected][value='#{folder.id}']"

    post projects_path, params: { project: { name: "Filed", project_folder_id: folder.id } }
    assert_equal folder, Project.find_by(name: "Filed").project_folder
  end
end
