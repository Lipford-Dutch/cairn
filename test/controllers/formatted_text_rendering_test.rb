require "test_helper"

# Rendering holds even for text that reached the database without being
# cleaned: no image from another site or from a url attribute, and no name
# of someone not on the project.
class FormattedTextRenderingTest < ActionDispatch::IntegrationTest
  setup do
    @message = messages(:kickoff)
    sign_in_as members(:teammate)
  end

  # Writes the body straight to the database, past the model's cleaning.
  def store_body(html)
    comment = @message.comment(by: members(:person), body: "<p>placeholder</p>")
    ActionText::RichText.where(record: comment).update_all(body: html)
    comment
  end

  def rendered_comment(comment)
    get project_message_path(projects(:alpha), @message)
    assert_response :success
    css_select("##{dom_id(comment)} .comment__body").first.to_html
  end

  test "an image from another site or a url attribute is not rendered" do
    theirs = upload_file("photo.png", by: members(:other))
    cards(:beta_card).revise(by: members(:other), description: embed(theirs))
    comment = store_body(<<~HTML)
      <p>Look</p><img src="https://tracker.example/plain.png">
      <action-text-attachment url="https://tracker.example/attached.png" content-type="image/png"></action-text-attachment>
      <action-text-attachment url="#{file_url(theirs)}" content-type="image/png"></action-text-attachment>
    HTML
    html = rendered_comment(comment)
    assert_match "Look", html
    assert_no_match "tracker.example", html
    assert_no_match "<img", html
  end

  test "a page never shows an image its viewer cannot fetch" do
    theirs = upload_file("photo.png", by: members(:other))
    cards(:beta_card).revise(by: members(:other), description: embed(theirs))
    comment = store_body(%(<p>x</p><action-text-attachment url="#{file_url(theirs)}" content-type="image/png"></action-text-attachment>))
    html = rendered_comment(comment)
    assert_no_match theirs.signed_id, html
    get file_url(theirs)
    assert_response :not_found
  end

  test "a stored mention of someone not on the project shows no name" do
    comment = store_body(%(<p>Ask <action-text-attachment sgid="#{members(:other).attachable_sgid}" content-type="application/vnd.cairn.mention"></action-text-attachment></p>))
    html = rendered_comment(comment)
    assert_no_match members(:other).name, html
    assert_match FormattedText::Cleaning::NOT_ON_PROJECT, CGI.unescapeHTML(html)
  end

  test "a mention stored before the rename renders, and the migration rewrites its content type" do
    old = %(<p>Ask <action-text-attachment sgid="#{members(:person).attachable_sgid}" content-type="application/vnd.pmb.mention"></action-text-attachment></p>)
    comment = store_body(old)
    assert_match members(:person).name, rendered_comment(comment)

    load Rails.root.join(Dir["db/migrate/*_rewrite_old_mention_content_type.rb"].sole).to_s
    ActiveRecord::Migration.suppress_messages { RewriteOldMentionContentType.new.up }

    stored = ActionText::RichText.find_by!(record: comment).body.to_html
    assert_includes stored, "application/vnd.cairn.mention"
    assert_not_includes stored, "vnd.pmb"
    assert_match members(:person).name, rendered_comment(comment)
  end

  test "pages carry a content security policy that keeps images to Cairn" do
    get project_message_path(projects(:alpha), @message)
    policy = response.headers["Content-Security-Policy"]
    assert policy, "no Content-Security-Policy header"
    assert_match(/img-src 'self' data: blob:(;|\z)/, policy)
    assert_match(/default-src 'self'/, policy)
    assert_match(/script-src 'self' 'nonce-[^']+'/, policy)
    assert_match(/object-src 'none'/, policy)
  end
end
