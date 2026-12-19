# What each Link v1 profile pins down (SPEC §11, §12): the events Cairn sends
# a peer of that app, the schema its events (both ways) and preview answers
# are checked against, and which of the peer's records an activity event is
# addressed to. A peer of any other app gets the rapport set, checked against
# the bare envelope, as before profiles were told apart.
module Link::Profile
  EVENTS = {
    "rapport" => %w[ project.created todo_list.completed hill_chart.milestone project.archived project.restored link.created link.deleted ],
    "techat" => %w[ todo_list.completed card.moved hill_chart.milestone check_in.answered project.archived link.created link.deleted ]
  }.freeze

  EVENT_SCHEMAS = { "rapport" => "rapport-cairn-events", "techat" => "cairn-techat-events" }.freeze
  PREVIEW_SCHEMAS = { "techat" => "cairn-techat-previews-response" }.freeze

  # The record types Cairn previews for a peer of each app (SPEC §7, §12.5).
  PREVIEW_TYPES = {
    "techat" => %w[ project card todo ]
  }.freeze
  DEFAULT_PREVIEW_TYPES = %w[ project card todo_list todo ].freeze

  # A peer's records an activity event goes to: Techat hears about a project
  # in the rooms linked to it, never in a thread or message a card came from
  # (SPEC §12.4).
  ACTIVITY_LINK_TYPES = { "techat" => %w[ room ] }.freeze

  # Techat previews rooms and threads only; a message link stays a plain link.
  PREVIEWABLE_TYPES = { "techat" => %w[ room thread ] }.freeze

  module_function

  def emits?(app, type)
    EVENTS.fetch(app, EVENTS["rapport"]).include?(type)
  end

  def events_schema(app)
    EVENT_SCHEMAS.fetch(app, "event-envelope")
  end

  def previews_schema(app)
    PREVIEW_SCHEMAS.fetch(app, "previews-response")
  end

  def preview_types(app)
    PREVIEW_TYPES.fetch(app, DEFAULT_PREVIEW_TYPES)
  end

  def activity_link_types(app)
    ACTIVITY_LINK_TYPES[app]
  end

  def previewable?(app, type)
    types = PREVIEWABLE_TYPES[app]
    types.nil? || types.include?(type)
  end

  def techat?(connection)
    connection.peer_app == "techat"
  end
end
