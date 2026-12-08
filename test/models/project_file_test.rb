require "test_helper"

class ProjectFileTest < ActiveSupport::TestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
  end

  test "uploads several files at once, titled by name, at the end of the folder" do
    ProjectLink.add(project: @project, by: @pat, url: "https://example.com")
    files = ProjectFile.upload(project: @project, by: @pat, files: [ vault_upload("photo.png"), vault_upload("notes.txt") ])
    assert_equal [ "photo", "notes" ], files.map(&:title)
    assert_equal [ "photo.png", "notes.txt" ], files.map(&:filename)
    assert files.all?(&:persisted?)
    assert_equal @pat.id, files.first.file.blob.metadata[Upload::UPLOADER_KEY]
    assert files.first.image?
    assert_not files.last.image?
    assert_equal "TXT", files.last.extension_label
    assert_operator files.first.position, :<, files.last.position
    assert_operator files.first.position, :>, @project.project_links.first.position
  end

  test "a file over the limit is refused before anything is stored" do
    before = Rails.configuration.x.max_file_size
    Rails.configuration.x.max_file_size = 10
    assert_no_difference [ "ProjectFile.count", "ActiveStorage::Blob.count" ] do
      error = assert_raises(Upload::TooBig) do
        ProjectFile.upload(project: @project, by: @pat, files: [ vault_upload("notes.txt"), vault_upload("photo.png") ])
      end
      assert_match(/larger than/, error.message)
    end
  ensure
    Rails.configuration.x.max_file_size = before
  end

  test "an upload needs files, and not too many" do
    assert_raises(Upload::Refused) { ProjectFile.upload(project: @project, by: @pat, files: []) }
    too_many = Array.new(ProjectFile::MAX_PER_UPLOAD + 1) { vault_upload("notes.txt") }
    assert_raises(Upload::Refused) { ProjectFile.upload(project: @project, by: @pat, files: too_many) }
  end

  test "only those who may change the project upload, and only into its folders" do
    assert_raises(NotAllowed) { upload_to_project(@project, "notes.txt", by: members(:other)) }
    assert_raises(NotAllowed) { upload_to_project(projects(:archived), "notes.txt", by: @pat) }
    theirs = Folder.create!(project: projects(:beta), created_by: members(:other), name: "Theirs")
    assert_raises(NotAllowed) { upload_to_project(@project, "notes.txt", by: @pat, folder: theirs) }
  end

  test "its bytes are seen by whoever sees the project, and no one else" do
    file = upload_to_project(@project, "photo.png", by: @pat)
    blob = file.file.blob
    assert_equal [ file ], Upload.items(blob)
    assert Access.new(members(:teammate)).see_file?(blob)
    assert Access.new(members(:owner)).see_file?(blob)
    assert_not Access.new(members(:other)).see_file?(blob)
    assert_not Access.new(members(:removed)).see_file?(blob)
    assert_not Access.new(nil).see_file?(blob)
  end

  test "its file cannot be carried into another project's text" do
    file = upload_to_project(@project, "photo.png", by: @pat)
    assert Upload.allowed_on?(file.file.blob, notes(:spec), by: @pat)
    theirs = Message.new(project: projects(:beta), author: members(:other), title: "x")
    assert_not Upload.allowed_on?(file.file.blob, theirs, by: members(:other))
  end

  test "search finds it by title, file name and description" do
    file = upload_to_project(@project, "notes.txt", by: @pat)
    file.revise(by: @pat, title: "Punch list", description: "Walkthrough with the inspector")
    [ "punch", "notes", "inspector" ].each do |word|
      results = Search.new(members(:teammate), word, kind: "file").results
      assert_equal [ file ], results.map(&:record), word
      assert_equal "file", results.first.kind
    end
    assert_empty Search.new(members(:other), "inspector").results
    file.remove(by: @pat)
    assert_empty Search.new(@pat, "inspector").results
  end

  test "comments, reactions and bookmarks work on a file" do
    file = upload_to_project(@project, "notes.txt", by: @pat)
    comment = file.comment(by: members(:teammate), body: "<p>Looks right</p>")
    assert comment.persisted?
    assert_equal :added, Reaction.toggle(reactable: file, by: members(:teammate), emoji: "👍")
    assert Bookmark.toggle!(file, by: members(:teammate))
    assert_equal "File", Bookmark.for(file, members(:teammate)).kind_name
    assert_raises(NotAllowed) { file.comment(by: members(:other), body: "<p>Hi</p>") }
  end
end
