require "test_helper"

# Docs & Files (v0.3) through the web: the page, folders, uploading, links,
# moving and reordering, and how a file is sent back.
class VaultControllerTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
    sign_in_as @pat
  end

  test "the Docs & Files page shows folders, docs, files and links with the toolbar" do
    folder = Folder.make(project: @project, by: @pat, name: "Drawings")
    upload_to_project(@project, "photo.png", by: @pat)
    upload_to_project(@project, "notes.txt", by: @pat)
    ProjectLink.add(project: @project, by: @pat, url: "https://example.com/atlas", title: "Atlas")

    get project_vault_path(@project)
    assert_response :success
    assert_select "nav.project-nav a[aria-current=page]", /Docs & Files/
    assert_select ".page-heading h1", "Docs & Files"
    assert_select "details.vault-new summary", /New/
    assert_select ".vault-new__items a", text: "New doc"
    assert_select ".vault-new__items a", text: "Upload files"
    assert_select ".vault-new__items a", text: "New folder"
    assert_select ".vault-new__items a", text: "Add link"
    assert_select "nav.segmented a", text: "Docs"
    assert_select "select#vault-sort option", text: "Title A–Z"
    assert_select "input[aria-label='Filter docs and files']"
    assert_select "button[data-view-mode=grid]"
    assert_select "button[data-view-mode=list]"
    assert_select "#vault-folders ##{dom_id(folder)} .vault-item__meta", "0 items"
    assert_select "#vault-items ##{dom_id(notes(:spec))} .vault-item__title", "Spec"
    assert_select "#vault-items .vault-item--file img.vault-item__image[src^='/files/']"
    assert_select "#vault-items .vault-item--file .vault-item__badge", "TXT"
    assert_select "#vault-items .vault-item--link .vault-item__title", "Atlas"
    assert_select "#vault-items .vault-item__handle", minimum: 2
    assert_no_match "/rails/active_storage", response.body
  end

  test "the type filter and sort narrow and order the page" do
    upload_to_project(@project, "notes.txt", by: @pat)
    get project_vault_path(@project, type: "files")
    assert_select "#vault-items .vault-item", 1
    assert_select "#vault-items .vault-item--doc", 0
    assert_select "nav.segmented a.segmented__option--active", "Files"

    get project_vault_path(@project, type: "docs", sort: "title")
    assert_equal [ "Decisions", "How-to", "Pat draft note", "Spec" ], css_select("#vault-items .vault-item__title").map(&:text)
    assert_select "#vault-items .vault-item__handle", 0
  end

  test "someone who cannot change the project sees no way to add" do
    sign_in_as members(:owner)
    get project_vault_path(projects(:archived))
    assert_response :success
    assert_select "details.vault-new", 0
  end

  test "make, open, rename and delete a folder" do
    post project_folders_path(@project), params: { folder: { name: "Permits" } }
    folder = @project.folders.last
    assert_redirected_to project_vault_path(@project)
    post project_folders_path(@project), params: { folder: { name: "City" }, parent_id: folder.id }
    inner = @project.folders.last
    assert_equal folder, inner.parent
    assert_redirected_to project_folder_path(@project, folder)

    get project_folder_path(@project, inner)
    assert_response :success
    assert_select ".page-heading h1", "City"
    assert_select "nav.breadcrumb a", "Permits"

    patch project_folder_path(@project, inner), params: { folder: { name: "County" } }
    assert_equal "County", inner.reload.name

    delete project_folder_path(@project, folder)
    assert Folder.exists?(folder.id), "a folder with a folder in it stays"
    assert_equal "Only an empty folder can be deleted. Move or delete what is in it first.", flash[:alert]
    delete project_folder_path(@project, inner)
    delete project_folder_path(@project, folder)
    assert_not Folder.exists?(folder.id)
  end

  test "a folder cannot be moved inside itself" do
    outer = Folder.make(project: @project, by: @pat, name: "Outer")
    inner = Folder.make(project: @project, by: @pat, name: "Inner", parent: outer)
    patch project_vault_move_path(@project), params: { folder: outer.id, to: inner.id }
    assert_nil outer.reload.parent_id
    assert_match(/inside it/, flash[:alert])
  end

  test "upload several files at once into a folder" do
    folder = Folder.make(project: @project, by: @pat, name: "Photos")
    get new_project_project_file_path(@project, folder_id: folder.id)
    assert_select "input[type=file][name='files[]'][multiple]"

    assert_difference -> { folder.project_files.count }, 2 do
      post project_project_files_path(@project), params: {
        folder_id: folder.id, files: [ fixture_file_upload("photo.png", "image/png"), fixture_file_upload("notes.txt", "text/plain") ] }
    end
    assert_redirected_to project_folder_path(@project, folder)
    assert_equal "Uploaded 2 files.", flash[:notice]
  end

  test "an upload over the limit is refused with nothing stored" do
    before = Rails.configuration.x.max_file_size
    Rails.configuration.x.max_file_size = 10
    assert_no_difference [ "ProjectFile.count", "ActiveStorage::Blob.count" ] do
      post project_project_files_path(@project), params: { files: [ fixture_file_upload("notes.txt", "text/plain") ] }
    end
    assert_response :unprocessable_entity
    assert_select ".form-errors", /larger than/
  ensure
    Rails.configuration.x.max_file_size = before
  end

  test "a file's page, edit, and one delete that moves it to the trash" do
    file = upload_to_project(@project, "notes.txt", by: @pat)
    get project_project_file_path(@project, file)
    assert_response :success
    assert_select "h1", "notes"
    assert_select "a.vault-detail__filename[href=?]", file_url(file.file.blob), "notes.txt"
    assert_select "#comments"
    assert_select ".reactions-bar"
    assert_select ".bookmark-button"

    patch project_project_file_path(@project, file), params: { project_file: { title: "Notes from site", description: "Walk-through" } }
    assert_redirected_to project_project_file_path(@project, file)
    assert_equal "Notes from site", file.reload.title

    get project_project_file_path(@project, file)
    assert_select ".menu__item", text: "Move to trash", count: 1
    assert_select ".menu__item", text: /Delete/, count: 0

    delete project_project_file_path(@project, file)
    assert file.reload.trashed?, "deleting moves it to the trash; it is deleted for good from there"

    link = ProjectLink.add(project: @project, by: @pat, url: "https://example.com", title: "Atlas")
    get project_project_link_path(@project, link)
    assert_select ".menu__item", text: "Move to trash", count: 1
    assert_select ".menu__item", text: /Delete/, count: 0
    delete project_project_link_path(@project, link)
    assert link.reload.trashed?
  end

  test "an uploaded image is shown inline and anything else is a sandboxed download" do
    image = upload_to_project(@project, "photo.png", by: @pat)
    get file_url(image.file.blob)
    assert_response :success
    assert_equal "image/png", response.media_type
    assert_match(/\Ainline/, response.headers["Content-Disposition"])

    [ [ "page.html", "text/html" ], [ "drawing.svg", "image/svg+xml" ], [ "page.html", "image/png" ] ].each do |name, declared|
      file = upload_to_project(@project, name, by: @pat, content_type: declared)
      get file_url(file.file.blob)
      assert_response :success
      assert_equal "application/octet-stream", response.media_type, name
      assert_match(/\Aattachment;/, response.headers["Content-Disposition"], name)
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      assert_equal "default-src 'none'; sandbox", response.headers["Content-Security-Policy"]
    end
  end

  test "a member not on the project cannot fetch a file in its Docs & Files" do
    file = upload_to_project(@project, "photo.png", by: @pat)
    sign_in_as members(:other)
    get file_url(file.file.blob)
    assert_response :not_found
    get project_project_file_path(@project, file)
    assert_response :not_found
  end

  test "add a link, and a javascript: or data: address is refused" do
    post project_project_links_path(@project), params: { project_link: { url: "https://example.com/specs", title: "" } }
    link = @project.project_links.last
    assert_equal "example.com", link.title
    assert_redirected_to project_vault_path(@project)

    [ "javascript:alert(document.cookie)", "data:text/html;base64,PHNjcmlwdD5hbGVydCgxKTwvc2NyaXB0Pg==" ].each do |url|
      assert_no_difference "ProjectLink.count" do
        post project_project_links_path(@project), params: { project_link: { url: url, title: "Click me" } }
      end
      assert_response :unprocessable_entity
      assert_select ".form-errors", /http:\/\/ or https:\/\//
    end

    patch project_project_link_path(@project, link), params: { project_link: { url: "javascript:alert(1)" } }
    assert_response :unprocessable_entity
    assert_equal "https://example.com/specs", link.reload.url

    get project_project_link_path(@project, link)
    assert_select "a.vault-detail__address[href='https://example.com/specs'][rel~=noopener][target=_blank]"
    assert_no_match(/javascript:/i, response.body)
  end

  test "comment and react on files and links" do
    file = upload_to_project(@project, "notes.txt", by: @pat)
    link = ProjectLink.add(project: @project, by: @pat, url: "https://example.com")
    sign_in_as members(:teammate)
    [ [ file, project_project_file_comments_path(@project, file), project_project_file_reaction_path(@project, file) ],
      [ link, project_project_link_comments_path(@project, link), project_project_link_reaction_path(@project, link) ] ].each do |item, comments, reaction|
      post comments, params: { comment: { body: "<p>Checked on site</p>" } }
      assert_response :see_other
      assert_equal 1, item.comments.count
      post reaction, params: { emoji: "🎉" }
      assert_equal 1, item.reactions.count
      get polymorphic_path([ @project, item ])
      assert_select ".comment", /Checked on site/
    end
    get project_vault_path(@project)
    assert_select "##{dom_id(file)} .vault-item__comments", /1/
  end

  test "move an item into a folder and back to the top" do
    folder = Folder.make(project: @project, by: @pat, name: "Archive")
    patch project_vault_move_path(@project), params: { item: "note-#{notes(:spec).id}", to: folder.id }
    assert_redirected_to project_folder_path(@project, folder)
    assert_equal folder, notes(:spec).reload.folder
    get project_note_path(@project, notes(:spec))
    assert_select ".writing__folder", /Archive/

    patch project_vault_move_path(@project), params: { item: "note-#{notes(:spec).id}", to: "" }
    assert_nil notes(:spec).reload.folder
  end

  test "moving someone else's draft or into another project's folder is not found" do
    folder = Folder.make(project: @project, by: @pat, name: "Archive")
    sign_in_as members(:teammate)
    patch project_vault_move_path(@project), params: { item: "note-#{notes(:pats_draft_note).id}", to: folder.id }
    assert_response :not_found
    theirs = Folder.create!(project: projects(:beta), created_by: members(:other), name: "Theirs")
    patch project_vault_move_path(@project), params: { item: "note-#{notes(:spec).id}", to: theirs.id }
    assert_response :not_found
    get project_folder_path(@project, theirs)
    assert_response :not_found
  end

  test "reorder saves the manual order" do
    file = upload_to_project(@project, "notes.txt", by: @pat)
    keys = [ "file-#{file.id}", "note-#{notes(:howto).id}", "note-#{notes(:spec).id}", "note-#{notes(:decisions).id}" ]
    patch project_vault_order_path(@project), params: { keys: keys }, as: :json
    assert_response :no_content
    get project_vault_path(@project)
    assert_equal [ "notes", "How-to", "Spec", "Decisions", "Pat draft note" ], css_select("#vault-items .vault-item__title").map(&:text)

    sign_in_as members(:other)
    patch project_vault_order_path(@project), params: { keys: keys.reverse }, as: :json
    assert_response :not_found
  end

  test "a new doc is written into the folder it was started in" do
    folder = Folder.make(project: @project, by: @pat, name: "Specs")
    get new_project_note_path(@project, folder_id: folder.id)
    assert_select "input[type=hidden][name=folder_id][value=?]", folder.id.to_s
    post project_notes_path(@project), params: { folder_id: folder.id, note: { title: "Slab spec", body: "<p>4 inch</p>" } }
    assert_equal folder, Note.find_by(title: "Slab spec").folder
  end

  test "the header's bookmark ribbon bookmarks a file, a link and a folder" do
    file = upload_to_project(@project, "notes.txt", by: @pat)
    link = ProjectLink.add(project: @project, by: @pat, url: "https://example.com")
    folder = Folder.make(project: @project, by: @pat, name: "Specs")
    [ file, link, folder ].each do |record|
      get polymorphic_path([ @project, record ])
      assert_select "##{bookmark_button_id(record)}"
      post bookmarks_path, params: { bookmarkable_type: record.class.name, bookmarkable_id: record.id }
      assert Bookmark.for(record, @pat), record.class.name
    end
    get bookmarks_path
    assert_select "body", /Specs/
  end

  private
    def bookmark_button_id(record)
      "bookmark_button_#{record.class.name.underscore}_#{record.id}"
    end
end
