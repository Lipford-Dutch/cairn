require "test_helper"

class FolderTest < ActiveSupport::TestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
  end

  def make(name, parent: nil, project: @project, by: @pat)
    Folder.make(project: project, by: by, name: name, parent: parent)
  end

  test "folders nest and keep their order" do
    plans = make("Plans")
    site = make("Site", parent: plans)
    survey = make("Survey", parent: plans)
    assert site.persisted?
    assert_equal [ site, survey ], plans.children.to_a
    assert_equal [ 0, 1 ], [ site.position, survey.position ]
    assert_equal [ plans ], site.ancestors
    assert_equal 2, site.depth
  end

  test "a folder cannot go inside itself or a folder inside it" do
    plans = make("Plans")
    site = make("Site", parent: plans)
    deep = make("Deep", parent: site)

    assert_not plans.move_to!(plans, by: @pat)
    assert_includes plans.errors[:parent], "cannot be the folder itself or a folder inside it"
    assert_not plans.reload.move_to!(deep, by: @pat)
    assert_nil plans.reload.parent_id
    assert deep.move_to!(nil, by: @pat)
    assert_nil deep.reload.parent_id
  end

  test "a folder's parent must be in the same project" do
    theirs = Folder.create!(project: projects(:beta), created_by: members(:other), name: "Theirs")
    folder = make("Mine", parent: theirs)
    assert_not folder.persisted?
    assert_includes folder.errors[:parent], "must be a folder in the same project"
    mine = make("Mine")
    assert_raises(NotAllowed) { mine.move_to!(theirs, by: @pat) }
  end

  test "folders nest only so deep" do
    parent = nil
    Folder::MAX_DEPTH.times { |i| parent = make("Level #{i}", parent: parent) }
    too_deep = make("Too deep", parent: parent)
    assert_not too_deep.persisted?
    assert_match(/too deep/, too_deep.errors[:parent].first)
  end

  test "only an empty folder is deleted" do
    folder = make("Specs")
    upload_to_project(@project, "notes.txt", by: @pat, folder: folder)
    assert_not folder.remove(by: @pat)
    assert Folder.exists?(folder.id)

    folder.project_files.each { |file| file.remove(by: @pat) }
    assert folder.reload.remove(by: @pat)
    assert_not Folder.exists?(folder.id)
  end

  test "only those who may change the project make or change folders" do
    assert_raises(NotAllowed) { make("Nope", by: members(:other)) }
    assert_raises(NotAllowed) { make("Old", project: projects(:archived)) }
    folder = make("Plans")
    assert_raises(NotAllowed) { folder.rename(by: members(:other), name: "Taken") }

    agent = members(:pats_agent)
    agent_token_on(@project)
    agent.read_only = true
    assert_raises(NotAllowed) { folder.rename(by: agent, name: "Read only") }
  end

  test "the item count counts what is directly inside, published docs only" do
    folder = make("Plans")
    make("Inner", parent: folder)
    Note.write(project: @project, by: @pat, title: "In it", folder: folder)
    Note.write(project: @project, by: @pat, title: "A draft in it", folder: folder, draft: true)
    ProjectLink.add(project: @project, by: @pat, url: "https://example.com", folder: folder)
    assert_equal 3, folder.item_count
  end
end
