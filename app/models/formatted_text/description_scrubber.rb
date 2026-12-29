# The sanitiser for a file's or link's description, which is plain text in
# paragraphs: the simple markup Rails keeps by default, and of that only what
# formatted text may hold. No tables, attachments or
# highlight colours (a plain <mark> stays).
class FormattedText::DescriptionScrubber < FormattedText::Scrubber
  def initialize
    super
    sanitizer = ActionText::ContentHelper.sanitizer.class
    self.tags = tags & sanitizer.allowed_tags.to_a
    self.attributes = attributes & sanitizer.allowed_attributes.to_a
  end
end
