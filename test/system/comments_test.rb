require "application_system_test_case"

# Comments, mentions and files in the browser: the picker, drag and drop and
# paste all go through Trix's upload to Cairn's own upload and file routes.
class CommentsTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
  end

  def item_pages
    { "card" => project_card_path(@project, cards(:frame_walls)),
      "to-do" => project_todo_path(@project, todos(:nails)),
      "message" => project_message_path(@project, messages(:kickoff)),
      "note" => project_note_path(@project, notes(:spec)) }
  end

  # Waits until every file in the editor has finished uploading (Trix gives
  # an attachment its sgid once the server has it).
  def assert_uploaded(count = 1)
    assert_selector "trix-editor figure[data-trix-attachment*='sgid']", count: count, wait: 10
  end

  def attach_with_picker(name)
    attach_file(file_fixture(name).to_s) { find("trix-toolbar .trix-button--icon-attach").click }
  end

  # Drops or pastes a file on an editor the way a browser does.
  def hand_file_to(editor, name, how)
    bytes = Base64.strict_encode64(File.binread(file_fixture(name)))
    page.execute_script(<<~JS, editor, bytes, name, Marcel::MimeType.for(name: name), how)
      const [ editor, bytes, name, type, how ] = arguments
      const file = new File([ Uint8Array.from(atob(bytes), c => c.charCodeAt(0)) ], name, { type })
      const data = new DataTransfer()
      data.items.add(file)
      editor.focus()
      const event = how === "drop"
        ? new DragEvent("drop", { dataTransfer: data, bubbles: true, cancelable: true })
        : new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true })
      editor.dispatchEvent(event)
    JS
  end

  def image_loaded?(image)
    page.evaluate_script("arguments[0].complete && arguments[0].naturalWidth > 0", image)
  end

  test "comment on each kind of item, with a file chosen from the picker" do
    sign_in members(:person)
    item_pages.each do |kind, path|
      visit path
      within(".comment-form") do
        find("trix-editor").send_keys("Photo for the #{kind}")
        attach_with_picker("photo.png")
        assert_uploaded
        click_on "Post comment"
      end
      within(".comment-list") do
        assert_selector ".comment__body", text: "Photo for the #{kind}"
        image = find(".comment__body img[src^='/files/']")
        assert image_loaded?(image), "the #{kind} comment's photo did not load"
      end
      assert_selector "#comment-count", text: "(1)"
    end
  end

  test "a file dropped on a card's description and one pasted into a comment" do
    sign_in members(:person)
    visit edit_project_card_path(@project, cards(:frame_walls))
    hand_file_to(find("trix-editor"), "notes.txt", "drop")
    assert_uploaded
    click_on "Save card"
    assert_text "Card saved."
    within(".card-description") { assert_link "notes.txt", href: %r{\A(http://[^/]+)?/files/} }

    within(".comment-form") do
      hand_file_to(find("trix-editor"), "photo.png", "paste")
      assert_uploaded
      click_on "Post comment"
    end
    assert image_loaded?(find(".comment__body img"))
  end

  test "a file over the size limit is refused before it uploads" do
    Rails.configuration.x.max_file_size = 10
    sign_in members(:person)
    visit project_message_path(@project, messages(:kickoff))
    within(".comment-form") do
      attach_with_picker("photo.png")
      assert_selector ".field-note", text: "photo.png is larger than the 10 Bytes limit"
      assert_no_selector "trix-editor figure"
    end
  ensure
    Rails.configuration.x.max_file_size = 25.megabytes
  end

  test "typing @ offers the project's members; the pick is highlighted and recorded" do
    sign_in members(:person)
    visit project_card_path(@project, cards(:frame_walls))
    within(".comment-form") do
      editor = find("trix-editor")
      editor.send_keys("Over to @sa")
      within(".mention-list") { assert_selector "[role=option]", text: "Sam Teammate" }
      editor.send_keys(:enter)
      assert_no_selector ".mention-list", visible: true
      editor.send_keys("for the studs")
      assert_selector "trix-editor .mention", text: "@Sam Teammate"
      click_on "Post comment"
    end
    assert_selector ".comment__body .mention", text: "@Sam Teammate"
    assert_selector ".comment__body", text: "for the studs"
    mention = Mention.sole
    assert_equal [ members(:teammate), members(:person) ], [ mention.member, mention.mentioned_by ]
  end

  test "someone viewing the item sees a new comment, an edit and a deletion without reloading" do
    sign_in members(:teammate)
    visit project_message_path(@project, messages(:kickoff))
    assert_text "No comments yet."

    using_session(:pat) do
      sign_in members(:person)
      visit project_message_path(@project, messages(:kickoff))
      fill_in_rich_textarea "Add a comment", with: "Lot is clear"
      click_on "Post comment"
      assert_selector ".comment__body", text: "Lot is clear"
      assert_no_selector "trix-editor", text: "Lot is clear"
    end
    assert_selector ".comment__body", text: "Lot is clear", wait: 10

    using_session(:pat) do
      within(".comment") do
        open_menu "More actions for this comment"
        click_on "Edit"
      end
      fill_in_rich_textarea "Comment", with: "Lot is clear from 7"
      click_on "Save comment"
      assert_text "Comment saved."
    end
    assert_selector ".comment__body", text: "Lot is clear from 7", wait: 10
    assert_selector ".comment", text: "edited"

    using_session(:pat) do
      within(".comment") do
        open_menu "More actions for this comment"
        accept_confirm { click_on "Delete" }
      end
      assert_text "Comment deleted."
    end
    assert_text "No comments yet.", wait: 10
  end
end
