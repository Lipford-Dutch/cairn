module FormattedTextHelper
  SKIP_BACKLINK_TAGS = %w[ code pre a script style ].to_set.freeze
  BARE_URL = %r{\bhttps?://[^\s<>"'\x60]+}i
  TRAILING_URL_PUNCTUATION = %w[ . , ; : ! ? ' " ].to_set.freeze

  # Renders Action Text rich text with [[Title]] backlink references in plain
  # text nodes turned into clickable .backlink-chip links when the target exists
  # in the project and the viewer may access.see? it. Never transforms text
  # inside <code>, <pre>, or existing <a> tags, and leaves unresolved or hidden
  # references as plain escaped text.
  #
  # When strip_backlinks: true (public share pages), [[Title]] is flattened to
  # plain text with no brackets or internal links. When share_token is present,
  # relative /files/... URLs carry ?share_token=... so inline images and
  # attachments load on public share pages.
  def render_formatted_text(rich_text, project: @project, source: nil, strip_backlinks: false, share_token: nil)
    return "".html_safe if rich_text.blank?

    html = rich_text.to_s
    needs_backlinks = html.include?("[[") && (strip_backlinks || project.present?)
    needs_share_urls = share_token.present? && html.include?("/files/")
    needs_autolinks = html.match?(BARE_URL)
    return html unless needs_backlinks || needs_share_urls || needs_autolinks

    fragment = Nokogiri::HTML5.fragment(html)
    modified = false

    if needs_backlinks
      text_nodes = collect_backlink_text_nodes(fragment)
      if text_nodes.any?
        if strip_backlinks
          text_nodes.each { |node| modified = true if strip_backlinks_in_text_node(node) }
        else
          titles = text_nodes.flat_map { |node| node.content.scan(Backlinkable::TITLE_REFERENCE).flatten }
          targets = resolve_backlink_targets(titles, project: project, source: source)
          if targets.any?
            text_nodes.each { |node| replace_backlinks_in_text_node(node, targets, project) }
            modified = true
          end
        end
      end
    end

    if needs_autolinks
      collect_autolink_text_nodes(fragment).each do |node|
        modified = true if autolink_urls_in_text_node(node)
      end
    end

    if needs_share_urls
      modified = true if append_share_token_to_file_urls(fragment, share_token)
    end

    return html unless modified

    fragment.to_html.html_safe # rubocop:disable Rails/OutputSafety -- sanitized Action Text HTML with Nokogiri-escaped links
  end

  # A file's or link's description: plain text in paragraphs, with little of any
  # markup typed into it (FormattedText::DescriptionScrubber).
  def plain_description(text)
    simple_format(text, {}, sanitize_options: { scrubber: FormattedText::DescriptionScrubber.new })
  end

  # The editor for formatted text in a project (Lexxy). Files come in by the
  # attach button, drag and drop or paste and upload through
  # UploadsController; typing @ offers the project's members to mention
  # (a <lexxy-prompt> with one item per member), and the pick goes in as a
  # Member attachment the server records as a Mention. The prompt offers
  # the team only on an item not shown to clients; mentions_for names the
  # item when the form's own record does not (a new comment).
  def formatted_text_field(form, attribute, project:, mentions_for: nil, **options)
    options[:value] ||= editor_value(form.object.public_send(attribute))
    tag.div class: "formatted-text", data: { controller: "formatted-text", formatted_text_limit_value: Upload.limit,
      action: "lexxy:file-accept->formatted-text#accept lexxy:upload-end->formatted-text#uploaded" } do
      safe_join([
        form.rich_textarea(attribute, **options) { safe_join([ mention_prompt(project, mentions_for || form.object), link_prompt(project) ]) },
        tag.p(class: "field-note", role: "alert", hidden: true, data: { formatted_text_target: "note" })
      ])
    end
  end

  # Whether a mentioned member is on the project being shown. The ids are
  # loaded once per request, however many mentions a page renders.
  def mention_on_project?(member)
    return false unless @project

    Current.mentionable_ids ||= {}
    ids = Current.mentionable_ids[@project.id] ||= @project.mentionable_members.ids.to_set
    ids.include?(member.id)
  end

  private
    EditorValue = Struct.new(:body)
    private_constant :EditorValue

    # The text as the editor opens it. How an attachment looks comes from Cairn's
    # own view of it, which Lexxy asks for, never from the stored markup.
    def editor_value(rich_text)
      return unless body = rich_text&.body

      EditorValue.new(body.fragment.update do |source|
        source.css(ActionText::Attachment.tag_name).each { |node| node.remove_attribute("content") }
      end)
    end

    def mention_prompt(project, item)
      items = project.mentionable_members(on: item).map do |member|
        tag.lexxy_prompt_item(search: member.name, sgid: member.attachable_sgid) do
          tag.template(member.name, type: "menu") +
            tag.template(render("members/mention", member: member), type: "editor", "content-type": Member::MENTION_TYPE)
        end
      end
      tag.lexxy_prompt(safe_join(items), trigger: "@", name: "mention", "empty-results": "No one on this project by that name")
    end

    def link_prompt(project)
      tag.lexxy_prompt(
        trigger: "[[",
        name: "backlink",
        src: project_link_suggestions_path(project),
        "remote-filtering": "",
        "insert-editable-text": "",
        "supports-space-in-searches": "",
        "empty-results": "No matching item in this project"
      )
    end

    def collect_backlink_text_nodes(fragment)
      nodes = []
      fragment.traverse do |node|
        next unless node.text? && node.content.include?("[[")
        next if node.ancestors.any? { |ancestor| SKIP_BACKLINK_TAGS.include?(ancestor.name) }

        nodes << node
      end
      nodes
    end

    def replace_backlinks_in_text_node(node, targets, project)
      content = node.content
      parts = []
      changed = false
      cursor = 0

      content.scan(Backlinkable::TITLE_REFERENCE) do
        match = Regexp.last_match
        target = targets[match[1].squish.downcase]
        next unless target

        changed = true
        parts << Nokogiri::XML::Text.new(content[cursor...match.begin(0)], node.document) if match.begin(0) > cursor

        link = Nokogiri::XML::Node.new("a", node.document)
        link["class"] = "backlink-chip"
        link["href"] = backlink_path(project, target)
        link["data-turbo-frame"] = "_top"
        link["title"] = "#{backlink_kind(target)}: #{target.title}"
        link.content = target.title
        parts << link

        cursor = match.end(0)
      end

      return unless changed

      parts << Nokogiri::XML::Text.new(content[cursor..], node.document) if cursor < content.length
      parts.each { |part| node.add_previous_sibling(part) }
      node.remove
    end

    def strip_backlinks_in_text_node(node)
      cleaned = node.content.gsub(Backlinkable::TITLE_REFERENCE) { Regexp.last_match[1].squish }
      return false if cleaned == node.content

      node.content = cleaned
      true
    end

    def collect_autolink_text_nodes(fragment)
      nodes = []
      fragment.traverse do |node|
        next unless node.text? && node.content.match?(BARE_URL)
        next if node.ancestors.any? { |ancestor| SKIP_BACKLINK_TAGS.include?(ancestor.name) }

        nodes << node
      end
      nodes
    end

    def autolink_urls_in_text_node(node)
      content = node.content
      parts = []
      changed = false
      cursor = 0

      content.scan(BARE_URL) do
        match = Regexp.last_match
        url = trim_trailing_url_punctuation(match[0])
        next unless valid_http_url?(url)

        changed = true
        parts << Nokogiri::XML::Text.new(content[cursor...match.begin(0)], node.document) if match.begin(0) > cursor

        link = Nokogiri::XML::Node.new("a", node.document)
        link["href"] = url
        link["target"] = "_blank"
        link["rel"] = "noopener noreferrer"
        link.content = url
        parts << link

        cursor = match.begin(0) + url.length
      end

      return false unless changed

      parts << Nokogiri::XML::Text.new(content[cursor..], node.document) if cursor < content.length
      parts.each { |part| node.add_previous_sibling(part) }
      node.remove
      true
    end

    def trim_trailing_url_punctuation(url)
      candidate = url.dup
      loop do
        last = candidate[-1]
        break if last.nil?

        if TRAILING_URL_PUNCTUATION.include?(last)
          candidate.chop!
        elsif last == ")" && candidate.count(")") > candidate.count("(")
          candidate.chop!
        elsif last == "]" && candidate.count("]") > candidate.count("[")
          candidate.chop!
        else
          break
        end
      end
      candidate
    end

    def valid_http_url?(url)
      uri = URI.parse(url)
      (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
    rescue URI::InvalidURIError
      false
    end

    def append_share_token_to_file_urls(fragment, share_token)
      changed = false
      query = URI.encode_www_form(share_token: share_token)
      fragment.css("img[src^='/files/'], a[href^='/files/']").each do |el|
        attr = el.name == "img" ? "src" : "href"
        url = el[attr]
        next if url.blank?

        separator = url.include?("?") ? "&" : "?"
        el[attr] = "#{url}#{separator}#{query}"
        changed = true
      end
      changed
    end
end
