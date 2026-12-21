require "application_system_test_case"

# Link v1 on a project's pages, as its team sees them: a room the chat linked
# from its side waits for a team member to accept it; a card sent from a chat
# keeps its Sent from chip when moved to another project and says "via" the
# chat in the activity; a paused chat shows only the room's address.
class LinkedRecordsTest < ApplicationSystemTestCase
  setup do
    @connection, = techat_connection
    @alpha = projects(:alpha)
  end

  test "a room the chat linked waits until a team member accepts it" do
    room = link_room(@connection, @alpha, title: "Launch room")
    room.update!(pending: true, preview_fetched_at: Time.current, status: "Active")

    sign_in members(:person)
    visit project_path(@alpha)
    within ".linked-record--waiting" do
      assert_text "Techat linked its room"
      assert_text "It sees nothing here until you accept."
      click_on "Accept"
    end
    assert_text "Accepted the link from Techat."
    assert_link "Open project chat"
    assert_no_selector ".linked-record--waiting"
    assert_not room.reload.pending?
  end

  test "a card sent from a chat thread keeps its Sent from chip when moved to another project" do
    link_room(@connection, @alpha)
    card = columns(:alpha_todo).add_card(by: members(:owner), title: "Fix the checkout")
    thread = "#{TECHAT_ORIGIN}/rooms/14/threads/thr_201"
    @connection.external_links.create!(project: @alpha, card: card, remote_app: "techat", remote_type: "thread",
      remote_id: "thr_201", remote_url: thread, title: "Checkout thread")
    Event.where(eventable: card, action: "created").update_all(link_connection_id: @connection.id)
    Card::Transfer.new(card: card, column: columns(:beta_todo), by: members(:owner)).call

    sign_in members(:owner)
    with_fake_peer(->(_sent) { [ 200, techat_room_preview(thread, type: "thread", id: "thr_201", title: "Checkout thread, renamed") ] }) do
      visit project_card_path(projects(:beta), card)
      frame = find("##{ActionView::RecordIdentifier.dom_id(card, :linked_records)}")
      scroll_to frame # the chip loads once it is in view
      within frame do
        assert_text "Sent from"
        assert_link "Checkout thread, renamed", href: thread
      end
    end

    visit project_activity_path(projects(:beta))
    assert_selector ".event__via", text: "via Techat"
  end

  test "a paused chat shows the room's address, with no Open project chat and no Unlink" do
    room = link_room(@connection, @alpha, title: "Launch room")
    room.update!(preview_fetched_at: Time.current, status: "Active")
    @connection.pause!(by: members(:owner))

    sign_in members(:person)
    visit project_path(@alpha)
    assert_link "Launch room", href: room.remote_url
    assert_no_link "Open project chat"
    assert_no_button "Unlink"
  end
end
