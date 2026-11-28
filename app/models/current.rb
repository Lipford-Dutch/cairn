class Current < ActiveSupport::CurrentAttributes
  attribute :session
  # Files and mentioned members loaded up front for rendering (see Attachables).
  attribute :attachables
  delegate :member, to: :session, allow_nil: true
end
