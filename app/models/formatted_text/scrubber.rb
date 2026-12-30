# The sanitiser for rendering formatted text (set in
# config/initializers/action_text.rb): Action Text's own allow-list plus what
# the editor (Lexxy) writes — code blocks with their language, tables,
# struck-through and underlined text, highlighted text — and an image only
# when it is one of Cairn's stored files (FilesController), so a page never
# asks another site for anything. Of an element's classes it keeps only the ones
# formatted text is written with (CLASSES). Saved text is cleaned already
# (FormattedText::Cleaning); this holds for whatever is in the database.
class FormattedText::Scrubber < Rails::HTML::PermitScrubber
  FILE_PATH = %r{\A/files/[^/?#]+/[^?#]+\z}

  EDITOR_TAGS = %w[ figure figcaption s u table thead tbody tfoot tr th td caption ].freeze
  EDITOR_ATTRIBUTES = %w[ data-language data-highlight-language colspan rowspan start ].freeze

  # Every class formatted text is written with. Any other is dropped when the
  # text is drawn; its element and words stay, and so does what is stored.
  CLASSES = [
    # The editor (Lexxy): a list item that holds only another list, tables, and
    # images side by side.
    *%w[ lexxy-nested-listitem lexxy-content__table-wrapper lexxy-content__table-cell--header attachment-gallery ],
    # Cairn's own views of a file and a mention, drawn before the text is scrubbed.
    *%w[ attachment attachment--preview attachment--file attachment__caption attachment__name attachment__size mention ],
    # Markdown from an agent (Kramdown): checklists and footnotes.
    *%w[ task-list task-list-item footnote footnotes reversefootnote ]
  ].freeze
  # The same for the names that vary: how many images are side by side, and a
  # code block's language.
  CODE_LANGUAGE = /[\w+#.-]+/
  CLASS_PATTERN = /\A(?:attachment-gallery--\d+|language-#{CODE_LANGUAGE})\z/

  # The language in the class of a code block made from Markdown, as it was sent
  # ("c#"), or as much of it as a label can hold ("ruby" of "ruby:app/a.rb").
  def self.code_language(names)
    names.to_s[/(?:\A|\s)language-(#{CODE_LANGUAGE})/, 1]
  end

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
      keep_known_classes(node)
    end
    super
  end

  private
    def keep_known_classes(node)
      return unless node["class"]

      kept = node["class"].split.select { |name| CLASSES.include?(name) || CLASS_PATTERN.match?(name) }
      kept.any? ? node["class"] = kept.join(" ") : node.remove_attribute("class")
    end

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
