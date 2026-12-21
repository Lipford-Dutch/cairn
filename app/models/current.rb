class Current < ActiveSupport::CurrentAttributes
  attribute :session
  # The AccessToken an API or MCP request acts through (Event.record notes it).
  attribute :access_token
  # Files and mentioned members loaded up front for rendering (see Attachables).
  attribute :attachables
  # Member ids on each project shown, for rendering mentions (FormattedTextHelper).
  attribute :mentionable_ids
  # The project the signed-in person is viewing as a client in this browser
  # ("View as client"); every Access built for them in the request reads it.
  attribute :client_view_id
  delegate :member, to: :session, allow_nil: true
end
