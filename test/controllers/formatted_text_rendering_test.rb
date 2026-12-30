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

  test "code blocks, tables and highlights render; scripts in them do not" do
    comment = store_body(<<~HTML)
      <pre data-language="javascript" onclick="alert(1)">const x = "&lt;script&gt;alert(1)&lt;/script&gt;"</pre>
      <table><tbody><tr><th colspan="2">Rooms</th></tr><tr><td>Hall</td><td style="position: fixed">Blue</td></tr></tbody></table>
      <p><mark style="background-color: var(--highlight-bg-2)">warm</mark> <mark style="color: red; position: fixed">loud</mark></p>
      <script>alert("in-body")</script><a href="javascript:alert(1)">bad link</a>
    HTML
    html = rendered_comment(comment)
    assert_match %(<pre data-language="javascript">), html
    assert_match %(<th colspan="2">Rooms</th>), html
    assert_match "<td>Blue</td>", html
    assert_match %(<mark style="background-color:var(--highlight-bg-2);">warm</mark>), html
    assert_match "<mark>loud</mark>", html
    assert_no_match "onclick", html
    assert_no_match "<script", html
    assert_no_match "position", html
    assert_no_match %r{href="javascript:}i, html
  end

  # What the editor, Cairn's own views and an agent's Markdown write.
  WRITTEN = <<~HTML.freeze
    <figure class="lexxy-content__table-wrapper"><table><tbody><tr><th class="lexxy-content__table-cell--header">Post</th></tr></tbody></table></figure>
    <ul><li class="lexxy-nested-listitem"><ul><li>Inner</li></ul></li></ul>
    <div class="attachment-gallery attachment-gallery--2">Gallery</div>
    <figure class="attachment attachment--preview"><figcaption class="attachment__caption">Caption</figcaption></figure>
    <figure class="attachment attachment--file"><span class="attachment__name">Name</span> <span class="attachment__size">Size</span></figure>
    <p><span class="mention">Sam</span></p>
    <ul class="task-list"><li class="task-list-item">Task</li></ul>
    <p>Noted <a href="#fn:1" class="footnote">1</a></p><div class="footnotes">Notes <a href="#fnref:1" class="reversefootnote">back</a></div>
    <pre><code class="language-ruby">puts 1</code></pre><pre><code class="language-objective-c++">int x;</code></pre>
  HTML

  def classes_in(html)
    Nokogiri::HTML5.fragment(html).css("[class]").flat_map { |node| node["class"].split }.uniq
  end

  def words_in(html)
    Nokogiri::HTML5.fragment(html).text.split
  end

  test "only the classes formatted text is written with are drawn; the element and its words stay" do
    comment = store_body(<<~HTML)
      <div class="sample-panel attachment sample-panel--wide">Boxed</div>
      <p class="sample-note sample-note--loud">Plain</p><ul class="sample-list\ttask-list\n Mention"><li>One</li></ul>
    HTML
    html = rendered_comment(comment)
    body = Nokogiri::HTML5.fragment(html).at_css(".lexxy-content")
    assert_equal "attachment", body.at_css("div")["class"]
    assert_equal "Boxed", body.at_css("div").text
    assert_equal "<p>Plain</p>", body.at_css("p").to_html
    assert_equal "task-list", body.at_css("ul")["class"]
    assert_equal "One", body.at_css("ul li").text
  end

  test "every class formatted text is written with is still there after a save, a redraw, a Markdown export and an import" do
    written = classes_in(WRITTEN)
    assert_empty FormattedText::Scrubber::CLASSES - written, "add each class to WRITTEN"

    @message.revise(by: members(:person), body: WRITTEN)
    assert_equal written.sort, classes_in(@message.reload.body.body.to_html).sort, "saved"
    2.times do
      get project_message_path(projects(:alpha), @message)
      drawn = css_select(".writing__body .lexxy-content").first.inner_html
      assert_equal written.sort, classes_in(drawn).sort, "drawn"
      assert_equal words_in(WRITTEN), words_in(drawn)
      @message.revise(by: members(:person), body: drawn)
    end

    markdown = MarkdownExport.from_html(@message.reload.body.body.to_html)
    %w[ Post Gallery Caption Name Size Sam Task Notes ].each { |word| assert_includes markdown, word }
    assert_includes markdown, "```ruby\nputs 1\n```"
    assert_includes markdown, "```objective-c++\nint x;\n```"

    bundle = { "name" => "Moved", "documents" => [ { "title" => "Doc", "content" => WRITTEN } ] }
    imported = Cairn::Import::Basecamp.import(JSON.generate(bundle), owner: members(:owner)).project.notes.sole
    assert_equal written.sort, classes_in(imported.body.to_s).sort - %w[ lexxy-content trix-content ], "imported"
  end

  test "an agent's Markdown keeps the classes its converter writes, and no others" do
    html = Cairn::AgentApi::Shapes.html("- [ ] one\n- [x] two\n\nSee[^1]\n\n```ruby\nputs 1\n```\n\nLast\n{: .sample-note}\n\n[^1]: Note")
    assert_equal %w[ footnote footnotes language-ruby reversefootnote task-list task-list-item ], classes_in(html).sort
    assert_includes words_in(html), "Last"
  end

  test "an earlier version of a doc is drawn the same way" do
    note = notes(:spec)
    revision = note.revisions.create!(title: "Before", body_html: %(<p class="sample-note">Old words</p><ul class="task-list"><li>x</li></ul>), body_plain: "Old words")
    get project_note_revision_path(note.project, note, revision)
    assert_select ".note-history__content p:not([class])", "Old words"
    assert_select ".note-history__content ul.task-list"
  end

  test "a file's and a link's description keep simple markup and every word, and nothing richer" do
    blob = upload_file("photo.png", by: members(:person))
    description = <<~HTML
      <b class="sample-note mention">Bold</b> words <a href="https://example.com/plan">plan</a>
      <table><tbody><tr><th colspan="2">Cell</th></tr></tbody></table>
      <mark style="color: var(--highlight-3)">Marked</mark> <span style="color: var(--highlight-3)">Span</span> <s>Struck</s> <u>Under</u>
      <pre data-language="ruby">Code</pre><figure><figcaption>Caption</figcaption></figure>
      <action-text-attachment sgid="#{blob.attachable_sgid}" content-type="image/png" content="&lt;p&gt;stored&lt;/p&gt;">Attached</action-text-attachment>
      <img src="https://tracker.example/plain.png">
    HTML
    project = projects(:alpha)
    file = upload_to_project(project, "notes.txt", by: members(:person))
    file.update!(description: description)
    link = project.project_links.create!(title: "Site", url: "https://example.com", created_by: members(:person), description: description)

    [ project_project_file_path(project, file), project_project_link_path(project, link) ].each do |path|
      get path
      drawn = css_select(".vault-detail__description").first
      assert_equal "Bold", drawn.at_css("b").text, path
      assert_equal [ "mention" ], classes_in(drawn.inner_html), path
      assert_equal "https://example.com/plan", drawn.at_css("a")["href"], path
      %w[ words Cell Marked Span Struck Under Code Caption Attached ].each { |word| assert_includes drawn.text, word, path }
      assert_empty drawn.css("table, tbody, tr, th, td, s, u, figure, figcaption, action-text-attachment, img"), path
      assert_empty drawn.css("[style], [data-language], [colspan], [sgid], [content], [content-type]"), path
    end
  end

  test "the editor shows a file by Cairn's own view of it, not by markup stored with it" do
    blob = upload_file("photo.png", by: members(:teammate))
    comment = @message.comment(by: members(:teammate), body: "<p>x</p>#{embed(blob)}<hr>")
    stored = %(<p>x</p><action-text-attachment sgid="#{blob.attachable_sgid}" url="#{file_url(blob)}" content-type="image/png" content="&lt;p&gt;stored&lt;/p&gt;"></action-text-attachment><hr>)
    ActionText::RichText.where(record: comment).update_all(body: stored)

    get edit_project_comment_path(projects(:alpha), comment)
    value = Nokogiri::HTML5.fragment(css_select("lexxy-editor").first["value"])
    attachment = value.at_css("action-text-attachment")
    assert_nil attachment["content"]
    assert_equal file_url(blob), attachment["url"]
    assert_equal blob.attachable_sgid, attachment["sgid"]
    assert value.at_css("hr")
  end

  test "a video from another site is not rendered" do
    comment = store_body(%(<p>Watch</p><action-text-attachment url="https://tracker.example/clip.mp4" content-type="video/mp4"></action-text-attachment>))
    html = rendered_comment(comment)
    assert_match "Watch", html
    assert_no_match "tracker.example", html
    assert_no_match "<video", html
  end

  test "the editor offers the project's members to mention and uploads to Cairn" do
    get edit_project_card_path(projects(:alpha), cards(:frame_walls))
    assert_response :success
    editor = css_select("lexxy-editor").sole
    assert_equal "/uploads", URI(editor["data-direct-upload-url"]).path
    prompt = css_select("lexxy-editor lexxy-prompt[trigger='@']").sole
    names = prompt.css("lexxy-prompt-item").map { |item| item["search"] }
    assert_equal projects(:alpha).mentionable_members.map(&:name).sort, names.sort
    assert_not_includes names, members(:other).name
    assert prompt.css("template[type=editor][content-type='application/vnd.cairn.mention']").any?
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
