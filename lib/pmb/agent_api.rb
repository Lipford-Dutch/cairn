module Pmb
  # What an agent can do through the HTTP API and the MCP endpoint, in one
  # place so the two behave the same. Each method finds its records through
  # the agent's Access (a project the agent is not on is not found), calls the
  # same model method the web UI calls with the agent as by:, and returns a
  # plain hash (see Shapes). Refusals are raised: NotAllowed (403),
  # ActiveRecord::RecordNotFound (404) and Invalid (422).
  class AgentApi
    # A change the model refused, with its reasons.
    class Invalid < StandardError; end

    ITEM_TYPES = %w[ card todo message note ].freeze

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
      Shapes.project_detail(access.projects.find(id), access)
    end

    def read_item(type, id)
      case type.to_s
      when "card" then Shapes.card(find_card(id))
      when "todo" then Shapes.todo(find_todo(id))
      when "message", "note" then Shapes.writing(find_writing(type, id))
      else raise Invalid, "type must be one of #{ITEM_TYPES.join(", ")}"
      end
    end

    # Adds a card at the bottom of a column (the board's first by default).
    def create_card(board_id:, title:, description: nil, column_id: nil, due_on: nil)
      board = Board.where(project_id: project_ids).find(board_id)
      column = column_id.present? ? board.columns.find(column_id) : board.columns.first
      card = column.add_card(by: agent, title: title)
      invalid!(card) unless card.persisted?

      details = { description: Shapes.html(description), due_on: due_on }.compact
      card.revise(by: agent, **details) || invalid!(card) if details.any?
      Shapes.card(card.reload)
    end

    # Edits a card's details and moves it; give only what changes.
    def update_card(id, title: nil, description: nil, due_on: nil, assignee_ids: nil, column_id: nil, position: nil)
      card = find_card(id)
      details = { title: title, description: description && Shapes.html(description), due_on: due_on, assignee_ids: assignee_ids }.compact
      card.revise(by: agent, **details) || invalid!(card) if details.any?
      place_card(card, column_id: column_id, position: position) if column_id.present? || !position.nil?
      Shapes.card(card.reload)
    end

    # Puts a card in a column at a place (0 is the top); no place means the bottom.
    def move_card(id, column_id:, position: nil)
      card = find_card(id)
      place_card(card, column_id: column_id, position: position)
      Shapes.card(card.reload)
    end

    def add_step(card_id, title:, assignee_id: nil, due_on: nil)
      step = find_card(card_id).add_step(by: agent, title: title, assignee_id: assignee_id, due_on: due_on)
      invalid!(step) unless step.persisted?
      Shapes.step(step)
    end

    # Ticks or unticks a step, or renames it.
    def update_step(id, completed: nil, title: nil)
      step = Step.joins(card: :board).where(boards: { project_id: project_ids }).find(id)
      step.revise(by: agent, title: title) || invalid!(step) unless title.nil?
      if completed == true then step.complete!(by: agent)
      elsif completed == false then step.reopen!(by: agent)
      end
      Shapes.step(step.reload)
    end

    def add_todo(todo_list_id, title:, notes: nil, due_on: nil)
      list = TodoList.where(project_id: project_ids).find(todo_list_id)
      todo = list.add_todo(by: agent, title: title, notes: Shapes.html(notes), due_on: due_on)
      invalid!(todo) unless todo.persisted?
      Shapes.todo(todo)
    end

    # Completes or reopens a to-do, or edits it.
    def update_todo(id, completed: nil, title: nil, notes: nil, due_on: nil)
      todo = find_todo(id)
      details = { title: title, notes: notes && Shapes.html(notes), due_on: due_on }.compact
      todo.revise(by: agent, **details) || invalid!(todo) if details.any?
      if completed == true then todo.complete!(by: agent)
      elsif completed == false then todo.reopen!(by: agent)
      end
      Shapes.todo(todo.reload)
    end

    def add_comment(type, id, body:)
      item = case type.to_s
      when "card" then find_card(id)
      when "todo" then find_todo(id)
      when "message", "note" then find_writing(type, id)
      else raise Invalid, "type must be one of #{ITEM_TYPES.join(", ")}"
      end
      comment = item.comment(by: agent, body: Shapes.html(body))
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
      raise Invalid, "kind must be one of #{Search::KINDS.join(", ")}" if kind.present? && !kind.in?(Search::KINDS)

      search = Search.new(agent, query, project_id: project_id, kind: kind)
      { query: search.query, results: search.results.map { |result| Shapes.search_result(result) } }
    end

    private
      def project_ids
        access.projects.select(:id)
      end

      def find_card(id)
        Card.joins(:board).where(boards: { project_id: project_ids }).find(id)
      end

      def find_todo(id)
        Todo.joins(:todo_list).where(todo_lists: { project_id: project_ids }).find(id)
      end

      # Drafts are found by their author alone.
      def find_writing(type, id)
        model = type.to_s == "message" ? Message : Note
        access.readable(model.where(project_id: project_ids)).find(id)
      end

      def place_card(card, column_id:, position:)
        column = column_id.present? ? card.board.columns.find(column_id) : card.column
        position = column.active_cards.where.not(id: card.id).size if position.nil?
        card.move_to(column, position: Integer(position), by: agent)
      rescue ArgumentError, TypeError => error
        raise Invalid, error.message
      end

      def invalid!(record)
        raise Invalid, record.errors.full_messages.to_sentence.presence || "that was refused"
      end
  end
end
