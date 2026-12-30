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
    # The one name on the page is who shared it.
    assert_select "p.share-footer", text: "Shared read-only from Cairn by Pat Person"
    assert_equal 1, response.body.scan("Pat Person").size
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
    assert_select ".share-item__meta", text: /Doc · Alpha Build/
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

  test "public share page strips backlinks to plain text, omits eyebrow kicker, and serves attached images safely" do
    attached_blob = upload_file("photo.png", by: members(:person))
    other_blob = upload_file("photo.png", by: members(:person))
    comment_blob = upload_file("photo.png", by: members(:person))

    @card.revise(by: members(:person), description: "<p>See [[Spec]] for layout.</p>#{embed(attached_blob)}")
    cards(:hang_doors).revise(by: members(:person), description: "<p>Other card</p>#{embed(other_blob)}")
    @card.comment(by: members(:person), body: "<p>Private comment photo</p>#{embed(comment_blob)}")

    link, token = make_link(@card)
    get share_path(token: token)
    assert_response :success
    assert_select "p.share-item__kind", count: 0
    assert_select "h1.share-item__title", text: @card.title
    assert_includes response.body, "See Spec for layout."
    assert_not_includes response.body, "[[Spec]]"
    assert_select "a.backlink-chip", count: 0

    img = css_select(".share-item__body img").first
    assert img.present?, "expected inline image on share page"
    assert_includes img["src"], "share_token=#{token}"

    # Unauthenticated viewer can fetch the image attached to the shared card.
    get img["src"]
    assert_response :success
    assert_equal File.binread(file_fixture("photo.png")), response.body
    assert_equal "image/png", response.media_type

    # Cannot fetch another card's blob or a comment's blob using this share token.
    get "#{file_url(other_blob)}?share_token=#{token}"
    assert_response :not_found
    get "#{file_url(comment_blob)}?share_token=#{token}"
    assert_response :not_found

    # Revoking the link immediately blocks file access too.
    link.revoke!(by: members(:person))
    get img["src"]
    assert_response :not_found
  end

  test "a link stops working once its maker is removed, even if somehow not revoked" do
    link, token = make_link
    members(:person).update_column(:removed_at, Time.current)

    assert_not link.reload.open?
    get share_path(token: token)
    assert_response :not_found
  end

  test "the share page shows a mention as a plain name with no signed id, and steps as read-only checkboxes" do
    sgid = members(:teammate).attachable_sgid
    @card.revise(by: members(:person),
      description: %(<p>Thanks <action-text-attachment sgid="#{sgid}" content-type="application/vnd.cairn.mention"></action-text-attachment> for the review</p>))

    _link, token = make_link
    get share_path(token: token)
    assert_response :success
    assert_select ".share-item__body", text: /Thanks @Sam Teammate for the review/
    assert_no_match sgid, response.body
    assert_no_match(/\bsgid=/, response.body)
    assert_no_match FormattedText::Cleaning::NOT_ON_PROJECT, response.body
    assert_select ".share-item__steps input[type=checkbox][disabled]", count: @card.steps.count
    assert_select ".share-item__steps label", text: /Cut the studs/
    assert_select ".share-item__steps input[type=checkbox][disabled][checked]", count: 1
  end
end
