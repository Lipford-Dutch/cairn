require "test_helper"

class VaultTest < ActiveSupport::TestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
    @folder = Folder.make(project: @project, by: @pat, name: "Plans")
    @doc = Note.write(project: @project, by: @pat, title: "Zoning doc", folder: @folder)
    @file = upload_to_project(@project, "notes.txt", by: @pat, folder: @folder)
    @link = ProjectLink.add(project: @project, by: @pat, url: "https://example.com", title: "Atlas", folder: @folder)
  end

  def vault(**options)
    Vault.new(@project, @pat, folder: @folder, **options)
  end

  test "a folder shows its docs, files and links in their order" do
    assert_equal [ @doc, @file, @link ], vault.items
    assert_equal [ @file ], vault(type: "files").items
    assert_equal [ @doc ], vault(type: "docs").items
    assert_equal [ @link ], vault(type: "links").items
  end

  test "sorting by title and newest" do
    assert_equal %w[ Atlas notes Zoning\ doc ], vault(sort: "title").items.map(&:title)
    @doc.update_column(:created_at, 1.hour.from_now)
    assert_equal @doc, vault(sort: "newest").items.first
  end

  test "the top shows only what is at the top, folders first, and never someone else's draft" do
    top = Vault.new(@project, members(:teammate))
    assert_equal [ @folder ], top.folders
    assert_includes top.items, notes(:spec)
    assert_not_includes top.items, @doc
    assert_not_includes top.items, notes(:pats_draft_note)
    assert_empty Vault.new(@project, members(:teammate), type: "files").folders
  end

  test "a draft started in a folder shows there to its author alone, after everything else" do
    draft = Note.write(project: @project, by: @pat, title: "Half done", folder: @folder, draft: true)
    assert_equal [ @doc, @file, @link, draft ], vault.items
    assert_not_includes Vault.new(@project, members(:teammate), folder: @folder).items, draft
  end

  test "All docs at the top lists the docs of every folder" do
    docs = Vault.new(@project, @pat, type: "docs").items
    assert_includes docs, @doc
    assert_includes docs, notes(:spec)
    assert_not_includes Vault.new(@project, @pat).items, @doc
  end

  test "reorder puts a folder's items in the given order" do
    Vault.reorder!(project: @project, folder: @folder, keys: [ "link-#{@link.id}", "note-#{@doc.id}", "file-#{@file.id}" ], by: @pat)
    assert_equal [ @link, @doc, @file ], vault.items
  end

  test "reorder refuses an item from elsewhere and changes nothing" do
    before = vault.items.map(&:position)
    [ "note-#{notes(:spec).id}", "note-#{notes(:pats_draft_note).id}", "file-999999", "bogus-1", "note-1 OR 1=1" ].each do |stray|
      assert_raises(NotAllowed) do
        Vault.reorder!(project: @project, folder: @folder, keys: [ "link-#{@link.id}", stray ], by: @pat)
      end
    end
    assert_equal before, vault.items.map(&:position)
    assert_raises(NotAllowed) do
      Vault.reorder!(project: @project, folder: @folder, keys: [ "link-#{@link.id}" ], by: members(:other))
    end
  end

  test "items move between folders, and not into another project's" do
    other = Folder.make(project: @project, by: @pat, name: "Other")
    @file.move_to_folder!(other, by: @pat)
    assert_equal other, @file.reload.folder
    @doc.move_to_folder!(nil, by: @pat)
    assert_nil @doc.reload.folder
    theirs = Folder.create!(project: projects(:beta), created_by: members(:other), name: "Theirs")
    assert_raises(NotAllowed) { @link.move_to_folder!(theirs, by: @pat) }
    assert_raises(NotAllowed) { @link.move_to_folder!(other, by: members(:other)) }
  end

  test "a note written into a folder of another project is refused" do
    theirs = Folder.create!(project: projects(:beta), created_by: members(:other), name: "Theirs")
    note = Note.write(project: @project, by: @pat, title: "Sneaky", folder: theirs)
    assert_not note.persisted?
    assert note.errors[:folder].any?
  end
end
