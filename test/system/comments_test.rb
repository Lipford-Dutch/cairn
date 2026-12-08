require "application_system_test_case"

# Comments, mentions and files in the browser: the picker, drag and drop and
# paste all go through Lexxy's upload to Cairn's own upload and file routes.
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
        type_in find("lexxy-editor"), "Photo for the #{kind}"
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
    hand_file_to(find("lexxy-editor .lexxy-editor__content"), "notes.txt", "drop")
    assert_uploaded
    click_on "Save card"
    assert_text "Card saved."
    within(".card-description") { assert_link "notes.txt", href: %r{\A(http://[^/]+)?/files/} }

    within(".comment-form") do
      hand_file_to(find("lexxy-editor .lexxy-editor__content"), "photo.png", "paste")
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
      assert_no_selector "lexxy-editor figure"
      assert_not_includes editor_value(find("lexxy-editor")), "action-text-attachment"
    end
  ensure
    Rails.configuration.x.max_file_size = 25.megabytes
  end

  test "typing @ offers the project's members; the pick is highlighted and recorded" do
    sign_in members(:person)
    visit project_card_path(@project, cards(:frame_walls))
    within(".comment-form") do
      editor = find("lexxy-editor")
      type_in editor, "Over to @"
      assert_selector ".lexxy-prompt-menu--visible [role=option]", text: "Pat Person"
      type_in editor, "sa"
      within(".lexxy-prompt-menu--visible") do
        assert_selector "[role=option]", count: 1
        assert_selector "[role=option][aria-selected]", text: "Sam Teammate"
      end
      type_in editor, :enter
      assert_no_selector ".lexxy-prompt-menu--visible"
      type_in editor, "for the studs"
      assert_selector "lexxy-editor .mention", text: "@Sam Teammate"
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
      assert_no_selector "lexxy-editor", text: "Lot is clear"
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
