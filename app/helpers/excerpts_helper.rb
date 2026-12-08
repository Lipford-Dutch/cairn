# Turns Action Text rich text or HTML into clean, space-separated plain text
# without squishing headings into paragraphs (e.g. <h1>Title</h1><p>Body</p>
# becomes "Title Body", never "TitleBody").
module ExcerptsHelper
  BLOCK_TAG_PATTERN = %r{</?(?:h[1-6]|p|div|li|tr|td|th|br|blockquote|pre|hr|ul|ol|table|section|article|header|footer|dt|dd)\b[^>]*>}i

  def self.plain_text(source)
    return "" if source.blank?

    if source.respond_to?(:body)
      html = source.body&.to_html.to_s
      return "" if html.blank?

      spaced = html.gsub(BLOCK_TAG_PATTERN) { |tag| " #{tag} " }
      ActionText::Content.new(spaced).to_plain_text.squish
    elsif source.is_a?(ActionText::Content)
      spaced = source.to_html.gsub(BLOCK_TAG_PATTERN) { |tag| " #{tag} " }
      ActionText::Content.new(spaced).to_plain_text.squish
    else
      text = source.to_s
      if text.include?("<")
        spaced = text.gsub(BLOCK_TAG_PATTERN) { |tag| " #{tag} " }
        Nokogiri::HTML5.fragment(spaced).text.squish
      else
        text.squish
      end
    end
  end

  def plain_excerpt(rich_text, length: 140)
    text = ExcerptsHelper.plain_text(rich_text)
    return if text.blank?

    truncate(text, length: length)
  end
end
