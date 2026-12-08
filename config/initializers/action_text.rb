# Rendered formatted text loads images only from Cairn's own stored files, and
# keeps only the markup the editor (Lexxy) writes
# (see app/models/formatted_text/scrubber.rb).
Rails.application.config.to_prepare do
  ActionText::ContentHelper.scrubber = FormattedText::Scrubber.new
end
