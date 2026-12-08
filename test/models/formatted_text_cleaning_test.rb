require "test_helper"

# Saved formatted text keeps text, links, the project's stored files and
# mentions of its members, and nothing that would fetch from elsewhere or
# name someone not on the project.
class FormattedTextCleaningTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @message = messages(:kickoff)
  end

  def saved_html(body)
    comment = @message.comment(by: @pat, body: body)
    assert comment.persisted?, comment.errors.full_messages.to_sentence
    comment.reload.body.body.to_html
  end

  test "an image from another site, in any form, is not kept" do
    html = saved_html(<<~HTML)
      <p>Look</p>
      <img src="https://tracker.example/plain.png">
      <action-text-attachment url="https://tracker.example/attached.png" content-type="image/png"></action-text-attachment>
      <action-text-attachment content="&lt;img src=&quot;https://tracker.example/content.png&quot;&gt;"></action-text-attachment>
      <a href="https://example.com/page">a link stays</a>
    HTML
    assert_no_match "tracker.example", html
    assert_no_match "<img", html
    assert_match "Look", html
    assert_match %(href="https://example.com/page"), html
  end

  test "an attachment from a url pointing at another project's file is not kept" do
    theirs = upload_file("photo.png", by: members(:other))
    cards(:beta_card).revise(by: members(:other), description: embed(theirs))
    html = saved_html(%(<p>Hi</p><action-text-attachment url="#{file_url(theirs)}" content-type="image/png"></action-text-attachment><img src="#{file_url(theirs)}">))
    assert_no_match theirs.signed_id, html
    assert_no_match "action-text-attachment", html
  end

  test "the project's own files and members' mentions are kept" do
    blob = upload_file("photo.png", by: @pat)
    html = saved_html("<p>For #{mention(members(:teammate))}</p>#{embed(blob)}")
    assert_includes html, blob.attachable_sgid
    assert_includes html, members(:teammate).attachable_sgid
  end

  test "a mention of someone not on the project becomes plain text without their name" do
    comment = @message.comment(by: @pat, body: "<p>Ask #{mention(members(:other))} and #{mention(members(:owner))}</p>")
    html = comment.reload.body.body.to_html
    assert_no_match members(:other).attachable_sgid, html
    assert_no_match members(:owner).attachable_sgid, html
    assert_includes comment.body.to_plain_text, "Ask #{FormattedText::Cleaning::NOT_ON_PROJECT} and #{FormattedText::Cleaning::NOT_ON_PROJECT}"
    assert_empty Mention.all
  end

  test "an attachment whose record is gone is dropped" do
    html = saved_html(%(<p>Hi</p><action-text-attachment sgid="not-a-real-sgid"></action-text-attachment>))
    assert_no_match "action-text-attachment", html
  end

  # What Lexxy writes: code blocks with their language, tables, highlights.
  test "the editor's code blocks, tables and highlights are kept, and stay plain text for search" do
    html = saved_html(<<~HTML)
      <pre data-language="ruby" data-highlight-language="ruby">def hello = puts("hi")</pre>
      <table><tbody><tr><th>Room</th><th>Paint</th></tr><tr><td>Kitchen</td><td>Eggshell</td></tr></tbody></table>
      <p><mark style="color: var(--highlight-3)">hot</mark> <s>gone</s> <u>under</u></p>
    HTML
    assert_match %(data-language="ruby"), html
    assert_match "<table>", html
    assert_match "<th>Room</th>", html
    assert_match "<mark", html
    text = @message.comments.last.body.to_plain_text
    assert_match 'def hello = puts("hi")', text
    assert_match "Kitchen", text
    assert_no_match "<", text
  end

  test "a video from another site is not kept" do
    html = saved_html(%(<p>Watch</p><action-text-attachment url="https://tracker.example/clip.mp4" content-type="video/mp4"></action-text-attachment>))
    assert_no_match "tracker.example", html
    assert_no_match "action-text-attachment", html
  end
end
