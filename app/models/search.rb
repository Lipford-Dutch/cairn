# Full-text search for one member: cards, steps, to-dos, messages, notes,
# comments, and the files and links in Docs & Files in the projects they can see, and nothing else. The web page, the
# HTTP API and the MCP endpoint all ask this:
#
#   search = Search.new(member, "deploy notes", project_id: 3, kind: "card")
#   search.results   # => [Search::Result, ...], best match first
#
# The index (SearchEntry) narrows by project, by draft owner and, in a
# project the member is a client on, to what is shown to clients, all in the
# query, so a page of results is a page of what they may see. Every hit is
# then loaded and checked with Access, so a stale row can never show a member
# something they may not see. Each word matches as a prefix ("depl" finds
# "deploy"), and every word must match. Cards, docs and messages come before
# to-dos, events, files and links, and those before steps and comments; best
# match first within each.
class Search
  KINDS = %w[ card step todo message note comment calendar_event check_in_answer file link ].freeze
  # The model each kind searches, where it is not the kind's own name.
  KIND_TYPES = { "file" => "ProjectFile", "link" => "ProjectLink" }.freeze
  # Open is anything not finished; done is a completed to-do or step, or a
  # card archived or in its board's last or Done column.
  STATUSES = %w[ open done ].freeze
  # How far down a model's results come, for the same words.
  TIERS = { "Card" => 0, "Note" => 0, "Message" => 0, "Step" => 2, "Comment" => 2 }.freeze
  LIMIT = 50
  # The furthest page offered: past it, add words.
  MAX_PAGE = 20
  MAX_WORDS = 12
  # The longest query taken, in characters; a longer one is refused (#error).
  MAX_LENGTH = 200

  attr_reader :query, :project_id, :kind, :status, :page

  def initialize(member, query, project_id: nil, kind: nil, status: nil, page: nil, limit: LIMIT)
    @member = member
    @access = Access.new(member)
    # Anything but text for the query, or a whole number for the project, is
    # treated as not given, so a malformed request cannot reach the index.
    @query = query.is_a?(String) ? query.squish : ""
    @project_id = whole_number(project_id)
    @kind = kind.presence_in(KINDS) if kind.is_a?(String)
    @status = status.presence_in(STATUSES) if status.is_a?(String)
    @page = (whole_number(page) || 1).clamp(1, MAX_PAGE)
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
    @results ||= searchable? ? Search::Result.load(hits.first(@limit), @access) : []
  end

  # Is there a page after this one?
  def more?
    searchable? && hits.size > @limit && page < MAX_PAGE
  end

  private
    def searchable?
      match_expression.present? && !error
    end

    def whole_number(value)
      value.to_i if value.is_a?(Integer) || (value.is_a?(String) && value.match?(/\A\d+\z/))
    end

    # One more row than a page, to know whether another page follows.
    def hits
      @hits ||= SearchEntry.connection.select_all(SearchEntry.sanitize_sql_array([ <<~SQL, *binds ])).to_a
        SELECT searchable_type, searchable_id,
          highlight(search_entries, 0, :mark_start, :mark_end) AS title,
          snippet(search_entries, 1, :mark_start, :mark_end, '…', 24) AS excerpt
        FROM search_entries
        WHERE search_entries MATCH :match
          AND project_id IN (:project_ids)
          AND (private_to_id IS NULL OR private_to_id = :member_id)
          #{"AND (project_id NOT IN (:client_project_ids) OR client_visible = 1)" if client_project_ids.any?}
          #{"AND searchable_type = :type" if kind}
          #{"AND done = :done" if status}
        ORDER BY #{tier_sql}, rank, searchable_type, searchable_id
        LIMIT :limit OFFSET :offset
      SQL
    end

    def tier_sql
      cases = TIERS.map { |type, tier| "WHEN #{SearchEntry.connection.quote(type)} THEN #{tier.to_i}" }.join(" ")
      "CASE searchable_type #{cases} ELSE 1 END"
    end

    def binds
      [ { match: match_expression, project_ids: project_ids.presence || [ nil ], member_id: @member&.id,
          client_project_ids: client_project_ids, done: status == "done" ? 1 : 0,
          type: kind && KIND_TYPES.fetch(kind) { kind.classify }, limit: @limit + 1, offset: (page - 1) * @limit,
          mark_start: SearchEntry::MARK_START, mark_end: SearchEntry::MARK_END } ]
    end

    def project_ids
      @project_ids ||= begin
        scope = @access.projects
        scope = scope.where(id: project_id) if project_id
        scope.ids
      end
    end

    # The projects searched that the member is a client on.
    def client_project_ids
      @client_project_ids ||= project_ids - @access.team_projects.where(id: project_ids).ids
    end

    # Each word of the query as a quoted prefix term, so nothing typed can be
    # read as FTS5 syntax. Nil when there is nothing to look for.
    def match_expression
      words = query.scan(/[[:alnum:]]+/).first(MAX_WORDS)
      words.map { |word| %("#{word}"*) }.join(" ").presence
    end
end
