# The sanitiser for rendering formatted text (set in
# config/initializers/action_text.rb): Action Text's own allow-list, and an
# image only when it is one of Cairn's stored files (FilesController), so a
# page never asks another site for anything. Saved text is cleaned already
# (FormattedText::Cleaning); this holds for whatever is in the database.
class FormattedText::Scrubber < Rails::HTML::PermitScrubber
  FILE_PATH = %r{\A/files/[^/?#]+/[^?#]+\z}

  def initialize
    super
    sanitizer = ActionText::ContentHelper.sanitizer.class
    self.tags = sanitizer.allowed_tags + [ ActionText::Attachment.tag_name, "figure", "figcaption" ]
    self.attributes = sanitizer.allowed_attributes + ActionText::Attachment::ATTRIBUTES
  end

  def scrub(node)
    if node.element? && node.name == "img" && !FILE_PATH.match?(node["src"].to_s)
      node.remove
      return STOP
    end
    # An attachment's url and href only matter to the editor; the page links
    # its files itself (active_storage/blobs/_blob).
    %w[ url href ].each { |name| node.remove_attribute(name) } if node.element? && node.name == ActionText::Attachment.tag_name
    super
  end
end
