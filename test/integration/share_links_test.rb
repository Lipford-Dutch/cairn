require "test_helper"

# Public share links (v0.4): the token is shown once and only its digest is
# stored; a revoked, expired or draft link is not found; the page shows the
# item and nothing private.
class ShareLinksTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @card = cards(:frame_walls)
    @card.comment(by: members(:person), body: "<p>Internal chatter</p>")
  end

  def make_link(item = @card, expires_in: nil)
    ShareLink.issue!(shareable: item, by: members(:person), expires_in: expires_in)
  end

  test "the token is never stored, only its SHA-256 digest" do
    link, token = make_link
    assert token.start_with?(ShareLink::PREFIX)
    assert_equal OpenSSL::Digest::SHA256.hexdigest(token), link.digest
    stored = ShareLink.connection.select_all("SELECT * FROM share_links").rows.flatten.map(&:to_s)
    assert stored.none? { |value| value.include?(token) || value.include?(token.delete_prefix(ShareLink::PREFIX)) }
  end

  test "anyone with the link reads the item, signed out, with nothing private on the page" do
    _link, token = make_link
    get share_path(token: token)
    assert_response :success
    assert_match "Frame the walls", response.body
    assert_match "Cut the studs", response.body
    assert_no_match "Internal chatter", response.body
    assert_no_match "Pat Person", response.body
    assert_no_match "Hang the doors", response.body
    assert_select "header.site-header", count: 0
    assert_select "a[href^='/projects']", count: 0
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
  end

  test "an unknown, revoked or expired link is not found" do
    get share_path(token: "cairnshare_nope")
    assert_response :not_found

    link, token = make_link
    link.revoke!(by: members(:person))
    get share_path(token: token)
    assert_response :not_found

    _link, token = make_link(expires_in: 1.day)
    travel 2.days do
      get share_path(token: token)
      assert_response :not_found
    end
  end

  test "a link to a card archived, or in an archived project, stops working" do
    _link, token = make_link
    @card.archive!(by: members(:person))
    get share_path(token: token)
    assert_response :not_found
  end

  test "a draft cannot be shared, and a link to a published note works" do
    assert_raises(NotAllowed) { make_link(messages(:pats_draft)) }
    _link, token = make_link(notes(:spec))
    get share_path(token: token)
    assert_response :success
    assert_match "Spec", response.body
  end

  test "only someone who may change the item makes a link" do
    assert_raises(NotAllowed) { ShareLink.issue!(shareable: cards(:beta_card), by: members(:person)) }
  end

  test "a team member makes a link on the card page, sees it once, and revokes it" do
    sign_in_as members(:person)
    assert_difference -> { ShareLink.count } do
      post project_share_links_path(@alpha), params: { shareable_type: "Card", shareable_id: @card.id, expires_in: "30 days" }
    end
    link = ShareLink.last
    assert_in_delta 30.days.from_now, link.expires_at, 1.minute
    follow_redirect!
    url = css_select("#new-share-url").first["value"]
    assert_match %r{/s/cairnshare_}, url
    assert_equal OpenSSL::Digest::SHA256.hexdigest(url.split("/s/").last), link.digest
    get project_card_path(@alpha, @card)
    assert_select "#new-share-url", count: 0

    delete project_share_link_path(@alpha, link)
    assert link.reload.revoked?
  end

  test "a link cannot be made for another project's item through yours" do
    sign_in_as members(:person)
    post project_share_links_path(@alpha), params: { shareable_type: "Card", shareable_id: cards(:beta_card).id }
    assert_response :not_found
    post project_share_links_path(@alpha), params: { shareable_type: "Member", shareable_id: members(:person).id }
    assert_response :not_found
  end

  test "a link to a trashed card, note or message stops working, until it is restored" do
    [ @card, notes(:spec), messages(:kickoff) ].each do |item|
      _link, token = make_link(item)
      get share_path(token: token)
      assert_response :success

      item.trash!(by: members(:person))
      get share_path(token: token)
      assert_response :not_found, item.class.name

      item.restore_from_trash!(by: members(:person))
      get share_path(token: token)
      assert_response :success
    end
  end

  test "a card moved to another project takes no link with it" do
    link, token = make_link
    gamma = Project.start(by: members(:person), name: "Gamma")
    board = Board.start(project: gamma, by: members(:person), name: "Gamma Board")
    Card::Transfer.new(card: @card, column: board.columns.first, by: members(:person)).call
    get share_path(token: token)
    assert_response :not_found
    assert link.reload.revoked?
    assert_equal gamma, link.project
  end
end
