# Turns a card, note, message or to-do into a readable Markdown file: its
# title, a few facts, its formatted text (headings, bold and italic, lists,
# code blocks with their language, links, quotes) and, for a card, its steps
# as a checklist.
class MarkdownExport
  attr_reader :item

  def initialize(item, seen_by: Access.new(nil))
    @item = item
    @access = seen_by
  end

  def filename
    "#{item.title.parameterize.presence || item.class.name.downcase}.md"
  end

  def to_markdown
    parts = [ "# #{item.title}", facts.presence&.join("\n"), body_markdown.presence, steps_markdown.presence ]
    parts.compact.join("\n\n") + "\n"
  end

  # Converts formatted text's HTML to Markdown.
  def self.from_html(html)
    fragment = Nokogiri::HTML5.fragment(html.to_s)
    Converter.new.blocks(fragment.children).strip.gsub(/\n{3,}/, "\n\n")
  end

  private
    def body_markdown
      text = item.formatted_text&.body
      return "" if text.blank?

      self.class.from_html(text.to_html)
    end

    def steps_markdown
      return "" unless item.is_a?(Card) && item.steps.any?

      lines = item.steps.map { |step| "- [#{step.completed? ? 'x' : ' '}] #{step.title}" }
      "## Steps\n\n#{lines.join("\n")}"
    end

    def facts
      lines = []
      case item
      when Card
        lines << "- Board: #{item.board.name}" << "- Column: #{item.column.name}"
        lines << "- Assigned to: #{item.assignees.map(&:name).join(', ')}" if item.assignees.any?
        lines << "- Labels: #{item.labels.map(&:name).join(', ')}" if item.labels.any?
        lines << "- Due: #{item.due_on.iso8601}" if item.due_on
        lines << "- Priority: #{item.priority_label}" if item.priority
        lines.concat dependency_lines("Blocked by", item.blockers_with_state(seen_by: @access))
        lines.concat dependency_lines("Blocking", item.blocking_with_state(seen_by: @access))
      when Todo
        lines << "- List: #{item.todo_list.name}" << "- Status: #{item.completed? ? 'Done' : 'Open'}"
        lines << "- Due: #{item.due_on.iso8601}" if item.due_on
      when Message, Note
        lines << "- Author: #{item.author.name}"
        lines << (item.draft? ? "- Draft" : "- Published: #{item.published_at.to_date.iso8601}")
      end
      lines
    end

    def dependency_lines(label, dependencies)
      dependencies.map do |card, finished|
        "- #{label}: #{card.title}#{" (Finished)" if finished}"
      end
    end

    # Walks the HTML tree. Block elements end with a blank line; inline ones
    # wrap their text.
    class Converter
      def blocks(nodes, depth: 0)
        nodes.map { |node| block(node, depth: depth) }.join
      end

      def block(node, depth: 0)
        return "" if node.text? && node.text.strip.empty?
        return "#{inline(node).strip}\n\n" if node.text?

        case node.name
        when /\Ah([1-6])\z/ then "#{'#' * Regexp.last_match(1).to_i} #{inline_children(node).strip}\n\n"
        when "p" then "#{inline_children(node).strip}\n\n"
        when "div", "section", "article", "action-text-content" then container(node, depth: depth)
        when "ul", "ol" then list(node, depth: depth) + (depth.zero? ? "\n" : "")
        when "pre" then code_block(node)
        when "blockquote" then blocks(node.children, depth: depth).strip.split("\n").map { |line| line.empty? ? ">" : "> #{line}" }.join("\n") + "\n\n"
        when "hr" then "---\n\n"
        when "br" then "\n"
        when "figure", "action-text-attachment" then "#{inline(node).strip}\n\n"
        else inline(node)
        end
      end

      # Trix and Lexxy wrap a paragraph in a div; a div of blocks is only a box.
      def container(node, depth:)
        if node.element_children.any? { |child| block_element?(child) }
          blocks(node.children, depth: depth)
        else
          text = inline_children(node).strip
          text.empty? ? "" : "#{text}\n\n"
        end
      end

      def list(node, depth:)
        ordered = node.name == "ol"
        node.element_children.select { |child| child.name == "li" }.each_with_index.map do |li, index|
          marker = ordered ? "#{index + 1}." : "-"
          nested = li.element_children.select { |child| %w[ ul ol ].include?(child.name) }
          text = li.children.reject { |child| nested.include?(child) }.map { |child| child.element? && child.name == "p" ? inline_children(child) : inline(child) }.join.strip
          "#{'  ' * depth}#{marker} #{text}\n" + nested.map { |sub| list(sub, depth: depth + 1) }.join
        end.join
      end

      def code_block(node)
        code = node.at_css("code") || node
        # The class first: it has what was sent, also in text saved when
        # data-language held only part of it. The editor saves no class.
        language = FormattedText::Scrubber.code_language(code["class"]) || node["data-language"].presence || code["data-language"].presence
        "```#{language unless language == 'plain'}\n#{code.text.chomp}\n```\n\n"
      end

      def inline_children(node)
        node.children.map { |child| inline(child) }.join
      end

      def inline(node)
        return node.text.gsub(/\s+/, " ") if node.text?
        return "" unless node.element?

        inner = inline_children(node)
        case node.name
        when "strong", "b" then wrap(inner, "**")
        when "em", "i" then wrap(inner, "_")
        when "s", "del", "strike" then wrap(inner, "~~")
        when "code" then "`#{node.text}`"
        when "a" then link(node, inner)
        when "br" then "  \n"
        when "img" then "![#{node['alt']}](#{node['src']})"
        when "action-text-attachment" then attachment(node, inner)
        else inner
        end
      end

      private
        def block_element?(node)
          return false unless node.element?

          %w[ p div h1 h2 h3 h4 h5 h6 ul ol pre blockquote hr figure ].include?(node.name)
        end

        def wrap(text, mark)
          stripped = text.strip
          stripped.empty? ? text : text.sub(stripped, "#{mark}#{stripped}#{mark}")
        end

        def link(node, inner)
          href = node["href"].to_s
          return inner if href.blank? || inner.strip == href

          "[#{inner.strip}](#{href})"
        end

        def attachment(node, inner)
          return "@#{node['content'].present? ? Nokogiri::HTML5.fragment(node['content']).text.strip.delete_prefix('@') : inner.strip}" if node["content-type"].to_s.include?("mention")

          name = node["filename"].presence || node["caption"].presence || inner.strip.presence || "attachment"
          node["url"].present? ? "[#{name}](#{node['url']})" : name
        end
    end
end
