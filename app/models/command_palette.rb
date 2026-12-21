# What the command palette (⌘K, v0.2) offers one member for what they typed:
# quick-create actions, navigation actions, projects (pinned first), boards and
# to-do lists by name, then cards, to-dos, messages and notes from Search. With
# nothing typed it offers the actions, the member's pinned and recent projects
# and their newest bookmarks. In create mode (create: "card", "todo", "doc", or
# "message") it asks for the project (with the current project first) and, for
# cards and to-dos, the board or list. Everything comes through Access, so
# nothing is offered that the member cannot see or change.
#
#   CommandPalette.new(member, "frame").items  # => [CommandPalette::Item, ...]
class CommandPalette
  Item = Data.define(:group, :kind, :title, :detail, :path, :step) do
    def initialize(group:, kind:, title:, detail: nil, path:, step: false)
      super
    end
  end

  CREATE_ACTIONS = [
    [ "New card", "card" ],
    [ "New to-do", "todo" ],
    [ "New doc", "doc" ],
    [ "New message", "message" ]
  ].freeze
  CREATE_KINDS = CREATE_ACTIONS.map(&:last).freeze
  CREATE_LABELS = CREATE_ACTIONS.to_h(&:reverse).freeze

  ACTIONS = [
    [ "Start a project", :new_project_path ],
    [ "What is next", :overview_path ],
    [ "My assignments", :assignments_path ],
    [ "Calendar", :calendar_path ],
    [ "My bookmarks", :bookmarks_path ],
    [ "My notes", :personal_notes_path ],
    [ "Agents", :agents_path ],
    [ "Notifications", :inbox_path ]
  ].freeze
  # Each group's most items.
  PER_GROUP = 6
  SEARCH_KINDS = %w[ card todo message note ].freeze

  attr_reader :query, :create_kind, :current_project_id

  def initialize(member, query, project_id: nil, create: nil, target_project_id: nil, board_id: nil, todo_list_id: nil)
    @member = member
    @access = Access.new(member)
    @query = query.is_a?(String) ? query.squish.first(Search::MAX_LENGTH) : ""
    @current_project_id = whole_number(project_id)
    @create_kind = create.presence_in(CREATE_KINDS) if create.is_a?(String)
    @target_project_id = whole_number(target_project_id)
    @board_id = whole_number(board_id)
    @todo_list_id = whole_number(todo_list_id)
  end

  def creating?
    create_kind.present?
  end

  def create_label
    CREATE_LABELS[create_kind]
  end

  def target_project
    return @target_project if defined?(@target_project)

    @target_project = @target_project_id ? changeable_projects.find_by(id: @target_project_id) : nil
  end

  def target_board
    return @target_board if defined?(@target_board)

    @target_board = (create_kind == "card" && target_project && @board_id) ? Board.active.where(project: target_project).find_by(id: @board_id) : nil
  end

  def target_todo_list
    return @target_todo_list if defined?(@target_todo_list)

    @target_todo_list = (create_kind == "todo" && target_project && @todo_list_id) ? TodoList.active.where(project: target_project).find_by(id: @todo_list_id) : nil
  end

  def form?
    (create_kind == "card" && target_board.present? && target_board.columns.ordered.any?) ||
      (create_kind == "todo" && target_todo_list.present?)
  end

  def step_heading
    return unless creating?

    parts = [ create_label ]
    if target_project
      parts << target_project.name
      parts << target_board.name if target_board
      parts << target_todo_list.name if target_todo_list
      parts << (create_kind == "card" ? "Choose a board" : "Choose a to-do list") unless form?
    else
      parts << "Choose a project"
    end
    parts.join(" · ")
  end

  def back_path
    return unless creating?

    if form?
      routes.command_palette_path(create: create_kind, project_id: current_project_id, target_project_id: target_project.id)
    elsif target_project
      routes.command_palette_path(create: create_kind, project_id: current_project_id)
    else
      routes.command_palette_path(project_id: current_project_id)
    end
  end

  def back_to_root?
    creating? && target_project.nil?
  end

  def items
    @items ||= if form?
      []
    elsif creating?
      create_step_items
    else
      query.empty? ? suggestions : matches
    end
  end

  def groups
    items.group_by(&:group)
  end

  private
    def suggestions
      create_actions + actions + pinned_projects + recent_projects + bookmarks
    end

    def matches
      create_actions + actions + projects + boards + todo_lists + searched + [ search_everything ]
    end

    def create_actions
      return [] unless can_create_in_any_project?

      CREATE_ACTIONS.filter_map do |title, kind|
        next unless query.empty? || words.all? { |word| title.downcase.include?(word) }

        Item.new(group: "Create", kind: "Create", title: title, detail: nil,
          path: routes.command_palette_path(create: kind, project_id: current_project_id), step: true)
      end
    end

    def actions
      ACTIONS.filter_map do |title, route|
        next if route == :new_project_path && !@access.create_project?
        next if route == :agents_path && @access.client_only?
        next unless query.empty? || words.all? { |word| title.downcase.include?(word) }

        Item.new(group: "Actions", kind: "Action", title: title, detail: nil, path: routes.public_send(route))
      end
    end

    def create_step_items
      if create_kind == "card" && target_project
        boards_for_create(target_project)
      elsif create_kind == "todo" && target_project
        todo_lists_for_create(target_project)
      else
        projects_for_create
      end
    end

    def projects_for_create
      scope = query.empty? ? changeable_projects : name_matches(changeable_projects, Project)
      pinned = Pin.where(member: @member).pluck(:project_id)
      ordered = scope.order(updated_at: :desc, id: :desc).to_a.sort_by do |project|
        if project.id == current_project_id
          [ 0, "" ]
        elsif pinned.include?(project.id)
          [ 1, project.name.downcase ]
        else
          [ 2, -project.updated_at.to_f ]
        end
      end

      ordered.map do |project|
        detail = project.id == current_project_id ? "Current project" : nil
        path, step = create_project_target(project)
        Item.new(group: "Projects", kind: "Project", title: project.name, detail: detail, path: path, step: step)
      end
    end

    def create_project_target(project)
      case create_kind
      when "doc" then [ routes.new_project_note_path(project), false ]
      when "message" then [ routes.new_project_message_path(project), false ]
      when "card", "todo"
        [ routes.command_palette_path(create: create_kind, project_id: current_project_id, target_project_id: project.id), true ]
      end
    end

    def boards_for_create(project)
      scope = Board.active.where(project: project).by_name
      scope = name_matches(scope, Board) unless query.empty?
      list = scope.to_a
      if list.empty? && query.empty?
        return [ Item.new(group: "Boards", kind: "Action", title: "Start a board", detail: project.name,
          path: routes.new_project_board_path(project)) ]
      end

      list.map do |board|
        Item.new(group: "Boards", kind: "Board", title: board.name, detail: project.name,
          path: routes.command_palette_path(create: "card", project_id: current_project_id,
            target_project_id: project.id, board_id: board.id), step: true)
      end
    end

    def todo_lists_for_create(project)
      scope = TodoList.active.where(project: project).ordered
      scope = name_matches(scope, TodoList) unless query.empty?
      list = scope.to_a
      if list.empty? && query.empty?
        return [ Item.new(group: "To-do lists", kind: "Action", title: "Start a to-do list", detail: project.name,
          path: routes.new_project_todo_list_path(project)) ]
      end

      list.map do |todo_list|
        Item.new(group: "To-do lists", kind: "To-do list", title: todo_list.name, detail: project.name,
          path: routes.command_palette_path(create: "todo", project_id: current_project_id,
            target_project_id: project.id, todo_list_id: todo_list.id), step: true)
      end
    end

    def pinned_projects
      visible_projects.where(id: Pin.where(member: @member).select(:project_id)).by_name.limit(PER_GROUP)
        .map { |project| project_item(project, group: "Pinned") }
    end

    def recent_projects
      visible_projects.where.not(id: Pin.where(member: @member).select(:project_id))
        .order(updated_at: :desc, id: :desc).limit(PER_GROUP).map { |project| project_item(project, group: "Projects") }
    end

    def bookmarks
      Bookmark.visible_to(@member, limit: PER_GROUP).map do |bookmark|
        Item.new(group: "Bookmarks", kind: bookmark.kind_name, title: bookmark.title,
          detail: (bookmark.project.name unless bookmark.bookmarkable.is_a?(Project)), path: bookmark.path)
      end
    end

    def projects
      pinned = Pin.where(member: @member).pluck(:project_id)
      name_matches(visible_projects, Project).by_name.limit(PER_GROUP * 3).to_a
        .sort_by { |project| pinned.include?(project.id) ? 0 : 1 }.first(PER_GROUP)
        .map { |project| project_item(project, group: "Projects") }
    end

    def boards
      name_matches(Board.where(project_id: @access.team_projects.active.select(:id)), Board).includes(:project).by_name
        .limit(PER_GROUP).map do |board|
          Item.new(group: "Boards", kind: "Board", title: board.name, detail: board.project.name, path: path_for(board))
        end
    end

    def todo_lists
      name_matches(TodoList.active.where(project_id: @access.team_projects.active.select(:id)), TodoList).includes(:project)
        .order(:name, :id).limit(PER_GROUP).map do |list|
          Item.new(group: "To-do lists", kind: "To-do list", title: list.name, detail: list.project.name, path: path_for(list))
        end
    end

    # Cards, to-dos, messages and notes the full-text index finds.
    def searched
      Search.new(@member, query, limit: PER_GROUP * 4).results
        .select { |result| SEARCH_KINDS.include?(result.kind) && !result.record.try(:trashed?) }.first(PER_GROUP * 2).map do |result|
          Item.new(group: "Items", kind: Bookmark.kind_name(result.record), title: result.record.title,
            detail: result.project.name, path: path_for(result.record))
        end
    end

    def search_everything
      Item.new(group: "Search", kind: "Search", title: "Search everything for “#{query}”", detail: nil,
        path: routes.search_path(q: query))
    end

    def project_item(project, group:)
      Item.new(group: group, kind: "Project", title: project.name, detail: nil, path: routes.project_path(project))
    end

    # Archived projects stay out of the way; they are still found by Search.
    def visible_projects
      @access.projects.active
    end

    def changeable_projects
      @access.team_projects.active
    end

    def can_create_in_any_project?
      @can_create_in_any_project ||= !@member&.read_only? && changeable_projects.exists?
    end

    # Every word typed must appear in the name, in any case.
    def name_matches(scope, model)
      words.reduce(scope) do |narrowed, word|
        narrowed.where(model.arel_table[:name].matches("%#{model.sanitize_sql_like(word)}%", "\\"))
      end
    end

    def whole_number(value)
      value.to_i if value.is_a?(Integer) || (value.is_a?(String) && value.match?(/\A\d+\z/))
    end

    def words
      @words ||= query.downcase.split.first(Search::MAX_WORDS)
    end

    def path_for(record)
      Bookmark.path_for(record)
    end

    def routes
      Rails.application.routes.url_helpers
    end
end
