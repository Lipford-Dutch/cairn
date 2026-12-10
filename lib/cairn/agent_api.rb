module Cairn
  # What an agent can do through the HTTP API and the MCP endpoint, in one
  # place so the two behave the same. Each method checks the shape of what it
  # is given (Input), finds its records through the agent's Access (a project
  # the agent is not on, or an item in the trash, is not found), calls the same
  # model method the web UI calls with the agent as by:, and returns a plain
  # hash (see Shapes). Refusals are raised: NotAllowed (403),
  # ActiveRecord::RecordNotFound (404) and Invalid (422).
  class AgentApi
    # A request of the wrong shape, or a change the model refused, with why.
    class Invalid < StandardError; end

    # What comments are taken on, and what read_item reads.
    ITEM_TYPES = %w[ card todo message note ].freeze
    READ_TYPES = (ITEM_TYPES + %w[ todo_list project_file project_link calendar_event check_in_answer ]).freeze

    attr_reader :agent, :access

    def initialize(agent)
      @agent = agent
      @access = Access.new(agent)
    end

    def read_only?
      agent.read_only?
    end

    def list_projects
      { projects: access.projects.by_name.map { |project| Shapes.project(project) } }
    end

    def read_project(id)
      Shapes.project_detail(access.projects.find(Input.id("project_id", id, required: true)), access)
    end

    def read_item(type, id)
      type = Input.choice("type", type, READ_TYPES) || Input.text("type", nil, required: true)
      id = Input.id("id", id, required: true)
      case type
      when "card" then Shapes.card(find_card(id))
      when "todo" then Shapes.todo(find_todo(id))
      when "todo_list" then Shapes.todo_list_detail(find_todo_list(id))
      when "project_file" then Shapes.project_file(find_project_file(id))
      when "project_link" then Shapes.project_link(find_project_link(id))
      when "calendar_event" then Shapes.calendar_event(find_calendar_event(id))
      when "check_in_answer" then Shapes.check_in_answer(find_check_in_answer(id))
      else Shapes.writing(find_writing(type, id))
      end
    end

    # Adds a card at the bottom of a column (the board's first by default).
    def create_card(board_id:, title:, **fields)
      unknown!(fields, %i[ description column_id due_on ])
      title = Input.text("title", title, required: true)
      details = { description: html(Input.text("description", fields[:description])),
        due_on: Input.date("due_on", fields[:due_on]) }.compact
      column_id = Input.id("column_id", fields[:column_id])

      board = Board.where(project_id: project_ids).find(Input.id("board_id", board_id, required: true))
      column = column_id ? board.columns.find(column_id) : board.columns.first
      card = column.add_card(by: agent, title: title)
      invalid!(card) unless card.persisted?

      card.revise(by: agent, **details) || invalid!(card) if details.any?
      Shapes.card(card.reload)
    end

    # Edits a card's details and moves it; give only what changes. A null or
    # empty due_on clears the date.
    def update_card(id, **changes)
      unknown!(changes, %i[ title description due_on assignee_ids column_id position ])
      details = {}
      details[:title] = Input.text("title", changes[:title], required: true) if changes.key?(:title)
      details[:description] = html(Input.text("description", changes[:description]).to_s) if changes.key?(:description)
      details[:due_on] = Input.date("due_on", changes[:due_on]) if changes.key?(:due_on)
      details[:assignee_ids] = Input.ids("assignee_ids", changes[:assignee_ids]) if changes.key?(:assignee_ids)
      column_id = Input.id("column_id", changes[:column_id])
      position = Input.position("position", changes[:position])

      card = find_card(Input.id("id", id, required: true))
      card.revise(by: agent, **details) || invalid!(card) if details.any?
      place_card(card, column_id: column_id, position: position) if column_id || position
      Shapes.card(card.reload)
    end

    # Puts a card in a column at a place (0 is the top); no place means the bottom.
    def move_card(id, column_id:, position: nil)
      column_id = Input.id("column_id", column_id, required: true)
      position = Input.position("position", position)
      card = find_card(Input.id("card_id", id, required: true))
      place_card(card, column_id: column_id, position: position)
      Shapes.card(card.reload)
    end

    def add_step(card_id, title:, assignee_id: nil, due_on: nil)
      title = Input.text("title", title, required: true)
      assignee_id = Input.id("assignee_id", assignee_id)
      due_on = Input.date("due_on", due_on)
      step = find_card(Input.id("card_id", card_id, required: true)).add_step(by: agent, title: title, assignee_id: assignee_id, due_on: due_on)
      invalid!(step) unless step.persisted?
      Shapes.step(step)
    end

    # Ticks or unticks a step, or renames it.
    def update_step(id, completed: nil, title: nil)
      completed = Input.boolean("completed", completed)
      title = Input.text("title", title)
      step = Step.joins(card: :board).where(boards: { project_id: project_ids }, cards: { trashed_at: nil }).find(Input.id("step_id", id, required: true))
      raise ActiveRecord::RecordNotFound unless access.see?(step)
      step.revise(by: agent, title: title) || invalid!(step) unless title.nil?
      if completed == true then step.complete!(by: agent)
      elsif completed == false then step.reopen!(by: agent)
      end
      Shapes.step(step.reload)
    end

    def add_todo(todo_list_id, title:, notes: nil, due_on: nil, assignee_ids: nil)
      title = Input.text("title", title, required: true)
      notes = html(Input.text("notes", notes))
      due_on = Input.date("due_on", due_on)
      assignee_ids = Input.ids("assignee_ids", assignee_ids) unless assignee_ids.nil?
      list = find_todo_list(Input.id("todo_list_id", todo_list_id, required: true))
      todo = list.add_todo(by: agent, title: title, notes: notes, due_on: due_on, assignee_ids: assignee_ids)
      invalid!(todo) unless todo.persisted?
      Shapes.todo(todo)
    end

    # Completes or reopens a to-do, or edits it; a null or empty due_on clears the date.
    def update_todo(id, **changes)
      unknown!(changes, %i[ completed title notes due_on assignee_ids ])
      completed = Input.boolean("completed", changes[:completed])
      details = {}
      details[:title] = Input.text("title", changes[:title], required: true) if changes.key?(:title)
      details[:notes] = html(Input.text("notes", changes[:notes]).to_s) if changes.key?(:notes)
      details[:due_on] = Input.date("due_on", changes[:due_on]) if changes.key?(:due_on)
      details[:assignee_ids] = Input.ids("assignee_ids", changes[:assignee_ids]) if changes.key?(:assignee_ids)

      todo = find_todo(Input.id("todo_id", id, required: true))
      todo.revise(by: agent, **details) || invalid!(todo) if details.any?
      if completed == true then todo.complete!(by: agent)
      elsif completed == false then todo.reopen!(by: agent)
      end
      Shapes.todo(todo.reload)
    end

    def add_comment(type, id, body:)
      type = Input.choice("type", type, ITEM_TYPES) || Input.text("type", nil, required: true)
      body = Input.text("body", body, required: true)
      id = Input.id("id", id, required: true)
      item = case type
      when "card" then find_card(id)
      when "todo" then find_todo(id)
      else find_writing(type, id)
      end
      comment = item.comment(by: agent, body: html(body))
      invalid!(comment) unless comment.persisted?
      Shapes.comment(comment)
    end

    # What is given to this agent and still to be done, from the same
    # Assignments the web page shows (M7).
    def assignments
      items = Assignments.new(agent).items.group_by(&:kind)
      {
        cards: items.fetch(:card, []).map { |item| Shapes.card_summary(item.record) },
        todos: items.fetch(:todo, []).map { |item| Shapes.todo_summary(item.record) },
        steps: items.fetch(:step, []).map { |item| Shapes.step(item.record) }
      }
    end

    # Full-text search through the same Search the web page uses (M11):
    # only what the agent can see, optionally in one project or of one kind.
    def search(query, project_id: nil, kind: nil)
      search = Search.new(agent, Input.text("q", query).to_s,
        project_id: Input.id("project_id", project_id), kind: Input.choice("kind", kind, Search::KINDS))
      raise Invalid, search.error if search.error
      { query: search.query, results: search.results.map { |result| Shapes.search_result(result) } }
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
      check_in = CheckIn.where(project_id: project_ids).find(Input.id("check_in_id", id, required: true))
      raise ActiveRecord::RecordNotFound unless access.see?(check_in)
      body = Input.text("body", body, required: true)
      asked_on = Input.date("asked_on", asked_on)
      answer = check_in.answer(by: agent, body: html(body), asked_on: asked_on)
      invalid!(answer) unless answer.persisted?
      Shapes.check_in_answer(answer)
    end

    private
      def project_ids
        access.projects.select(:id)
      end

      def find_card(id)
        card = Card.not_trashed.joins(:board).where(boards: { project_id: project_ids }).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(card)

        card
      end

      def find_todo(id)
        todo = Todo.not_trashed.joins(:todo_list).where(todo_lists: { project_id: project_ids }).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(todo)

        todo
      end

      def find_todo_list(id)
        list = TodoList.where(project_id: project_ids).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(list)

        list
      end

      # Drafts are found by their author alone.
      def find_writing(type, id)
        model = type == "message" ? Message : Note
        access.readable(model.not_trashed.where(project_id: project_ids)).find(id)
      end

      def find_project_file(id)
        file = ProjectFile.not_trashed.where(project_id: project_ids).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(file)

        file
      end

      def find_project_link(id)
        link = ProjectLink.not_trashed.where(project_id: project_ids).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(link)

        link
      end

      def find_calendar_event(id)
        event = CalendarEvent.where(project_id: project_ids).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(event)

        event
      end

      def find_check_in_answer(id)
        answer = CheckInAnswer.joins(:check_in).where(check_ins: { project_id: project_ids }).find(id)
        raise ActiveRecord::RecordNotFound unless access.see?(answer)

        answer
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
