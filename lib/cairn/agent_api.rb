module Cairn
  # What a member, an agent or a person through their own token, can do through
  # the HTTP API and the MCP endpoint, in one place so the two behave the same
  # (the catalog of it is Cairn::Operations). Each method checks the shape of what it
  # is given (Input), finds its records through the agent's Access (a project
  # the agent is not on, or an item in the trash, is not found), calls the same
  # model method the web UI calls with the agent as by:, and returns a plain
  # hash (see Shapes). Refusals are raised: NotAllowed (403),
  # ActiveRecord::RecordNotFound (404) and Invalid (422).
  class AgentApi
    # A request of the wrong shape, or a change the model refused, with why.
    class Invalid < StandardError; end

    # What comments are taken on, and what read_item reads.
    ITEM_TYPES = %w[ card todo message note project_file project_link calendar_event check_in_answer ].freeze
    READ_TYPES = %w[ card todo message note todo_list milestone project_file project_link calendar_event check_in_answer board check_in work_request ].freeze
    MARKDOWN_TYPES = %w[ card todo message note ].freeze

    include Finding, Listing, Projects, Boards, Cards, Todos, Writings, Docs, Calendar, Conversation, Trash, Feed, Work

    # The member acting, whichever kind; agent for short.
    attr_reader :agent, :access, :base_url

    def initialize(agent, base_url: nil)
      @agent, @base_url = agent, base_url.to_s
      @access = Access.new(agent)
    end

    def read_only?
      agent.read_only?
    end

    # May it, through the token acting? Raises NotAllowed when not.
    def allow!(scope)
      return if allows?(scope)

      raise NotAllowed, scope.to_s == "write" ? "this token is read-only" : "this token does not have the #{scope} scope"
    end

    def allows?(scope)
      return agent.access_token.allows?(scope) if agent.access_token

      scope.to_s == "read" || !read_only?
    end

    # Was a wait answered at once because every waiting slot was taken?
    def cut_short?
      @cut_short == true
    end

    # Who is acting, and what their token allows.
    def me
      { member: Shapes.member(agent), scopes: agent.access_token&.granted_scopes || [], token: agent.access_token&.name.presence,
        owned_by: agent.owned_by && Shapes.member(agent.owned_by), starts_projects: access.create_project?, version: Cairn::VERSION }
    end

    # Every project, or with limit or cursor a page of them as data.
    def list_projects(limit: nil, cursor: nil)
      return Page.of(access.projects, limit: limit, cursor: cursor) { |project| Shapes.project(project) } if limit || cursor

      { projects: access.projects.by_name.map { |project| Shapes.project(project) } }
    end

    def read_project(id)
      Shapes.project_detail(access.projects.find(Input.id("project_id", id, required: true)), access)
    end

    # With format "markdown", a card, to-do, message or note as one Markdown text.
    def read_item(type, id, format: nil)
      type = Input.choice("type", type, READ_TYPES) || Input.text("type", nil, required: true)
      return read_markdown(type, id) if Input.choice("format", format, %w[ json markdown ]) == "markdown"

      record = find(type, id)
      case type
      when "todo_list" then Shapes.todo_list_detail(record, access: access)
      when "milestone" then Shapes.milestone_detail(record, access: access)
      when "board" then Shapes.board_detail(record)
      when "check_in" then Shapes.check_in(record, for_member: agent)
      when "message", "note" then Shapes.writing(record)
      when "work_request" then Cairn::Work::Shapes.work(record.tap(&:recheck!), base_url)
      when "card" then Shapes.card(record, access: access)
      when "todo" then Shapes.todo(record, access: access)
      else Shapes.public_send(type, record)
      end
    end

    # Adds a card at the bottom of a column (the board's first by default).
    def create_card(board_id:, title:, **fields)
      unknown!(fields, %i[ description column_id due_on priority milestone_id ])
      title = Input.text("title", title, required: true)
      details = { description: html(Input.text("description", fields[:description])),
        due_on: Input.date("due_on", fields[:due_on]), priority: Input.choice("priority", fields[:priority], Card::Priority::NAMES),
        milestone_id: Input.id("milestone_id", fields[:milestone_id]) }.compact
      column_id = Input.id("column_id", fields[:column_id])

      board = Board.where(project_id: project_ids).find(Input.id("board_id", board_id, required: true))
      column = column_id ? board.columns.find(column_id) : board.columns.first
      card = column.add_card(by: agent, title: title)
      invalid!(card) unless card.persisted?

      card.revise(by: agent, **details) || invalid!(card) if details.any?
      Shapes.card(card.reload, access: access)
    end

    # Edits a card's details and moves it; give only what changes. A null or
    # empty due_on clears the date, and a null or empty priority clears it.
    # blocked_by_ids replaces what the card waits on.
    def update_card(id, **changes)
      unknown!(changes, %i[ title description due_on priority milestone_id assignee_ids blocked_by_ids column_id position recurrence_rule on_hold on_hold_reason ])
      details = repeat_and_hold(changes)
      details[:title] = Input.text("title", changes[:title], required: true) if changes.key?(:title)
      details[:description] = html(Input.text("description", changes[:description]).to_s) if changes.key?(:description)
      details[:due_on] = Input.date("due_on", changes[:due_on]) if changes.key?(:due_on)
      details[:priority] = Input.choice("priority", changes[:priority], Card::Priority::NAMES) if changes.key?(:priority)
      details[:milestone_id] = Input.id("milestone_id", changes[:milestone_id]) if changes.key?(:milestone_id)
      details[:assignee_ids] = Input.ids("assignee_ids", changes[:assignee_ids]) if changes.key?(:assignee_ids)
      details[:blocked_by_ids] = Input.ids("blocked_by_ids", changes[:blocked_by_ids]) if changes.key?(:blocked_by_ids)
      column_id = Input.id("column_id", changes[:column_id])
      position = Input.position("position", changes[:position])

      card = find_card(Input.id("id", id, required: true))
      card.revise(by: agent, **details) || invalid!(card) if details.any?
      place_card(card, column_id: column_id, position: position) if column_id || position
      Shapes.card(card.reload, access: access)
    end

    # Puts a card in a column at a place (0 is the top); no place means the bottom.
    def move_card(id, column_id:, position: nil)
      column_id = Input.id("column_id", column_id, required: true)
      position = Input.position("position", position)
      card = find_card(Input.id("card_id", id, required: true))
      place_card(card, column_id: column_id, position: position)
      Shapes.card(card.reload, access: access)
    end

    def add_step(card_id, title:, assignee_id: nil, due_on: nil)
      title = Input.text("title", title, required: true)
      assignee_id = Input.id("assignee_id", assignee_id)
      due_on = Input.date("due_on", due_on)
      step = find_card(Input.id("card_id", card_id, required: true)).add_step(by: agent, title: title, assignee_id: assignee_id, due_on: due_on)
      invalid!(step) unless step.persisted?
      Shapes.step(step)
    end

    # Ticks or unticks a step, renames it, gives it to someone, dates it or
    # puts it at a place.
    def update_step(id, completed: nil, title: nil, **changes)
      unknown!(changes, %i[ due_on assignee_id position ])
      details = {}
      details[:due_on] = Input.date("due_on", changes[:due_on]) if changes.key?(:due_on)
      details[:assignee_id] = Input.id("assignee_id", changes[:assignee_id]) if changes.key?(:assignee_id)
      position = Input.position("position", changes[:position])
      completed = Input.boolean("completed", completed)
      title = Input.text("title", title)
      details[:title] = title unless title.nil?
      step = find("step", Input.id("step_id", id, required: true))
      step.revise(by: agent, **details) || invalid!(step) if details.any?
      step.move_to(position, by: agent) if position
      if completed == true then step.complete!(by: agent)
      elsif completed == false then step.reopen!(by: agent)
      end
      Shapes.step(step.reload)
    end

    def add_todo(todo_list_id, title:, notes: nil, due_on: nil, assignee_ids: nil, todo_group_id: nil, recurrence_rule: nil)
      title = Input.text("title", title, required: true)
      notes = html(Input.text("notes", notes))
      due_on = Input.date("due_on", due_on)
      assignee_ids = Input.ids("assignee_ids", assignee_ids) unless assignee_ids.nil?
      list = find_todo_list(Input.id("todo_list_id", todo_list_id, required: true))
      todo = list.add_todo(by: agent, title: title, notes: notes, due_on: due_on, assignee_ids: assignee_ids,
        todo_group_id: Input.id("todo_group_id", todo_group_id), recurrence_rule: Input.text("recurrence_rule", recurrence_rule))
      invalid!(todo) unless todo.persisted?
      Shapes.todo(todo, access: access)
    end

    # Completes or reopens a to-do, or edits it; a null or empty due_on clears the date.
    def update_todo(id, **changes)
      unknown!(changes, %i[ completed title notes due_on assignee_ids recurrence_rule on_hold on_hold_reason todo_group_id todo_list_id position ])
      completed = Input.boolean("completed", changes[:completed])
      details = repeat_and_hold(changes)
      details[:title] = Input.text("title", changes[:title], required: true) if changes.key?(:title)
      details[:notes] = html(Input.text("notes", changes[:notes]).to_s) if changes.key?(:notes)
      details[:due_on] = Input.date("due_on", changes[:due_on]) if changes.key?(:due_on)
      details[:assignee_ids] = Input.ids("assignee_ids", changes[:assignee_ids]) if changes.key?(:assignee_ids)

      todo = find_todo(Input.id("todo_id", id, required: true))
      todo.revise(by: agent, **details) || invalid!(todo) if details.any?
      place_todo(todo, changes) if (changes.keys & %i[ todo_group_id todo_list_id position ]).any?
      if completed == true then todo.complete!(by: agent)
      elsif completed == false then todo.reopen!(by: agent)
      end
      Shapes.todo(todo.reload, access: access)
    end

    def add_comment(type, id, body:)
      type = Input.choice("type", type, ITEM_TYPES) || Input.text("type", nil, required: true)
      body = Input.text("body", body, required: true)
      comment = find(type, id).comment(by: agent, body: html(body))
      invalid!(comment) unless comment.persisted?
      Shapes.comment(comment)
    end

    # What is given to this agent and still to be done, from the same
    # Assignments the web page shows (M7).
    def assignments
      items = Assignments.new(agent).items.group_by(&:kind)
      {
        cards: items.fetch(:card, []).map { |item| Shapes.card_summary(item.record, access: access) },
        todos: items.fetch(:todo, []).map { |item| Shapes.todo_summary(item.record) },
        steps: items.fetch(:step, []).map { |item| Shapes.step(item.record) }
      }
    end

    # Full-text search through the same Search the web page uses (M11):
    # only what the agent can see, optionally in one project, of one kind,
    # open or done, and paged.
    def search(query, project_id: nil, kind: nil, status: nil, page: nil)
      search = Search.new(agent, Input.text("q", query).to_s,
        project_id: Input.id("project_id", project_id),
        kind: Input.choice("kind", kind, Search::KINDS),
        status: Input.choice("status", status, Search::STATUSES),
        page: Input.integer("page", page, min: 1, cap: Search::MAX_PAGE))
      raise Invalid, search.error if search.error
      {
        query: search.query,
        page: search.page,
        has_more: search.more?,
        results: search.results.map { |result| Shapes.search_result(result) }
      }
    end

    def list_check_ins(project_id)
      project = access.projects.find(Input.id("project_id", project_id, required: true))
      raise ActiveRecord::RecordNotFound if access.client_on?(project)
      check_ins = project.check_ins.ordered.includes({ participants: :owned_by }, answers: { member: :owned_by })
      {
        project: Shapes.project(project),
        check_ins: check_ins.map { |check_in| Shapes.check_in(check_in, for_member: agent) }
      }
    end

    def answer_check_in(id, body:, asked_on: nil)
      check_in = find("check_in", id)
      body = Input.text("body", body, required: true)
      asked_on = Input.date("asked_on", asked_on)
      answer = check_in.answer(by: agent, body: html(body), asked_on: asked_on)
      invalid!(answer) unless answer.persisted?
      Shapes.check_in_answer(answer)
    end

    private
      def find_card(id)
        find("card", id)
      end

      def find_todo(id)
        find("todo", id)
      end

      def find_todo_list(id)
        find("todo_list", id)
      end

      # The fields cards and to-dos share for repeating and waiting.
      def repeat_and_hold(changes)
        details = {}
        if changes.key?(:recurrence_rule)
          details[:recurrence_rule] = Input.choice("recurrence_rule", changes[:recurrence_rule], Recurring::RULES) || "none"
        end
        details[:on_hold] = Input.boolean("on_hold", changes[:on_hold]) || false if changes.key?(:on_hold)
        details[:on_hold_reason] = Input.text("on_hold_reason", changes[:on_hold_reason]) if changes.key?(:on_hold_reason)
        details
      end

      def place_card(card, column_id:, position:)
        column = column_id ? card.board.columns.find(column_id) : card.column
        position = column.active_cards.where.not(id: card.id).size if position.nil?
        card.move_to(column, position: position, by: agent)
      rescue ArgumentError => error
        raise Invalid, error.message
      end

      def html(text)
        Shapes.html(text)
      end

      def unknown!(given, known)
        extra = given.keys.map(&:to_sym) - known
        raise Invalid, "unknown field#{"s" if extra.size > 1}: #{extra.join(", ")}" if extra.any?
      end

      def invalid!(record)
        raise Invalid, record.errors.full_messages.to_sentence.presence || "that was refused"
      end
  end
end
