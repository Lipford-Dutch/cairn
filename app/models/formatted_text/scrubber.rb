# The sanitiser for rendering formatted text (set in
# config/initializers/action_text.rb): Action Text's own allow-list plus what
# the editor (Lexxy) writes — code blocks with their language, tables,
# struck-through and underlined text, highlighted text — and an image only
# when it is one of Cairn's stored files (FilesController), so a page never
# asks another site for anything. Saved text is cleaned already
# (FormattedText::Cleaning); this holds for whatever is in the database.
class FormattedText::Scrubber < Rails::HTML::PermitScrubber
  FILE_PATH = %r{\A/files/[^/?#]+/[^?#]+\z}

  EDITOR_TAGS = %w[ figure figcaption s u table thead tbody tfoot tr th td caption ].freeze
  EDITOR_ATTRIBUTES = %w[ data-language data-highlight-language colspan rowspan start ].freeze

  # The only inline style kept: the editor's text and background highlight
  # colours, which name one of its own colour variables.
  HIGHLIGHT_STYLE = /\A\s*(?:background-)?color:\s*var\(--highlight-(?:bg-)?[1-9]\)\s*\z/

  def initialize
    super
    sanitizer = ActionText::ContentHelper.sanitizer.class
    self.tags = sanitizer.allowed_tags + [ ActionText::Attachment.tag_name ] + EDITOR_TAGS
    self.attributes = sanitizer.allowed_attributes + ActionText::Attachment::ATTRIBUTES + EDITOR_ATTRIBUTES + [ "style" ]
  end

  def scrub(node)
    if node.element? && node.name == "img" && !FILE_PATH.match?(node["src"].to_s)
      node.remove
      return STOP
    end
    if node.element?
      # An attachment's url and href only matter to the editor; the page links
      # its files itself (active_storage/blobs/_blob).
      %w[ url href ].each { |name| node.remove_attribute(name) } if node.name == ActionText::Attachment.tag_name
      keep_highlight_style(node)
    end
    super
  end

  private
    def keep_highlight_style(node)
      return unless node["style"]

      kept = node["style"].split(";").select { |declaration| HIGHLIGHT_STYLE.match?(declaration) }
      if kept.any? && %w[ mark span ].include?(node.name)
        node["style"] = kept.map(&:strip).join("; ")
      else
        node.remove_attribute("style")
      end
    end
end
