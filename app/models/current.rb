class Current < ActiveSupport::CurrentAttributes
  attribute :session
  # Files and mentioned members loaded up front for rendering (see Attachables).
  attribute :attachables
  # Member ids on each project shown, for rendering mentions (FormattedTextHelper).
  attribute :mentionable_ids
  delegate :member, to: :session, allow_nil: true
end
