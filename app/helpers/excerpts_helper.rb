# Turns Action Text rich text or HTML into clean, space-separated plain text
# without squishing headings into paragraphs (e.g. <h1>Title</h1><p>Body</p>
# becomes "Title Body", never "TitleBody").
module ExcerptsHelper
  BLOCK_TAG_PATTERN = %r{</?(?:h[1-6]|p|div|li|tr|td|th|br|blockquote|pre|hr|ul|ol|table|section|article|header|footer|dt|dd)\b[^>]*>}i

  def self.plain_text(source)
    return "" if source.blank?

    if source.respond_to?(:body) || source.is_a?(ActionText::Content)
      html = source.respond_to?(:body) ? source.body&.to_html : source.to_html
      ActionText::Content.new(space_block_tags(html.to_s)).to_plain_text.squish
    else
      text = source.to_s
      text = Nokogiri::HTML5.fragment(space_block_tags(text)).text if text.include?("<")
      text.squish
    end
  end

  def self.space_block_tags(html)
    html.gsub(BLOCK_TAG_PATTERN) { |tag| " #{tag} " }
  end

  def plain_excerpt(rich_text, length: 140)
    text = ExcerptsHelper.plain_text(rich_text)
    return if text.blank?

    truncate(text, length: length)
  end
end
