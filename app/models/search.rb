# Full-text search for one member: cards, steps, to-dos, messages, notes,
# comments, and the files and links in Docs & Files in the projects they can see, and nothing else. The web page, the
# HTTP API and the MCP endpoint all ask this:
#
#   search = Search.new(member, "deploy notes", project_id: 3, kind: "card")
#   search.results   # => [Search::Result, ...], best match first
#
# The index (SearchEntry) narrows by project and by draft owner; every hit is
# then loaded and checked with Access, so a stale row can never show a member
# something they may not see. Each word matches as a prefix ("depl" finds
# "deploy"), and every word must match.
class Search
  KINDS = %w[ card step todo message note comment calendar_event file link ].freeze
  # The model each kind searches, where it is not the kind's own name.
  KIND_TYPES = { "file" => "ProjectFile", "link" => "ProjectLink" }.freeze
  LIMIT = 50
  MAX_WORDS = 12
  # The longest query taken, in characters; a longer one is refused (#error).
  MAX_LENGTH = 200

  attr_reader :query, :project_id, :kind

  def initialize(member, query, project_id: nil, kind: nil, limit: LIMIT)
    @member = member
    @access = Access.new(member)
    # Anything but text for the query, or a whole number for the project, is
    # treated as not given, so a malformed request cannot reach the index.
    @query = query.is_a?(String) ? query.squish : ""
    @project_id = project_id.to_i if project_id.is_a?(Integer) || (project_id.is_a?(String) && project_id.match?(/\A\d+\z/))
    @kind = kind.presence_in(KINDS) if kind.is_a?(String)
    @limit = limit
  end

  # The projects a search can be narrowed to.
  def projects
    @access.projects.order(:name, :id)
  end

  # Why the search cannot be run, or nil.
  def error
    "The search is too long (at most #{MAX_LENGTH} characters)" if query.length > MAX_LENGTH
  end

  def results
    @results ||= match_expression && !error ? Search::Result.load(hits, @access) : []
  end

  private
    def hits
      SearchEntry.connection.select_all(SearchEntry.sanitize_sql_array([ <<~SQL, *binds ])).to_a
        SELECT searchable_type, searchable_id,
          highlight(search_entries, 0, :mark_start, :mark_end) AS title,
          snippet(search_entries, 1, :mark_start, :mark_end, '…', 24) AS excerpt
        FROM search_entries
        WHERE search_entries MATCH :match
          AND project_id IN (:project_ids)
          AND (private_to_id IS NULL OR private_to_id = :member_id)
          #{"AND searchable_type = :type" if kind}
        ORDER BY rank, searchable_type, searchable_id
        LIMIT :limit
      SQL
    end

    def binds
      [ { match: match_expression, project_ids: project_ids.presence || [ nil ], member_id: @member&.id,
          type: kind && KIND_TYPES.fetch(kind) { kind.classify }, limit: @limit, mark_start: SearchEntry::MARK_START, mark_end: SearchEntry::MARK_END } ]
    end

    def project_ids
      scope = @access.projects
      scope = scope.where(id: project_id) if project_id
      scope.ids
    end

    # Each word of the query as a quoted prefix term, so nothing typed can be
    # read as FTS5 syntax. Nil when there is nothing to look for.
    def match_expression
      words = query.scan(/[[:alnum:]]+/).first(MAX_WORDS)
      words.map { |word| %("#{word}"*) }.join(" ").presence
    end
end
