# Rendered formatted text loads images only from pmb's own stored files
# (see app/models/formatted_text/scrubber.rb).
Rails.application.config.to_prepare do
  ActionText::ContentHelper.scrubber = FormattedText::Scrubber.new
end
