# What the command palette (⌘K, v0.2) offers one member for what they typed:
# quick actions, then projects (pinned first), boards and to-do lists by
# name, then cards, to-dos, messages and notes from Search. With nothing
# typed it offers the quick actions, the member's pinned and recent projects
# and their newest bookmarks. Everything comes through Access, so nothing is
# offered that the member cannot see.
#
#   CommandPalette.new(member, "frame").items  # => [CommandPalette::Item, ...]
class CommandPalette
  Item = Data.define(:group, :kind, :title, :detail, :path)

  ACTIONS = [
    [ "Start a project", :new_project_path ],
    [ "What is next", :overview_path ],
    [ "My assignments", :assignments_path ],
    [ "My bookmarks", :bookmarks_path ],
    [ "My notes", :personal_notes_path ],
    [ "Agents", :agents_path ],
    [ "Notifications", :inbox_path ]
  ].freeze
  # Each group's most items.
  PER_GROUP = 6
  SEARCH_KINDS = %w[ card todo message note ].freeze

  attr_reader :query

  def initialize(member, query)
    @member = member
    @access = Access.new(member)
    @query = query.is_a?(String) ? query.squish.first(Search::MAX_LENGTH) : ""
  end

  def items
    @items ||= query.empty? ? suggestions : matches
  end

  def groups
    items.group_by(&:group)
  end

  private
    def suggestions
      actions + pinned_projects + recent_projects + bookmarks
    end

    def matches
      actions + projects + boards + todo_lists + searched + [ search_everything ]
    end

    def actions
      ACTIONS.filter_map do |title, route|
        next if route == :new_project_path && !@access.create_project?
        next if route == :agents_path && @access.client_only?
        next unless query.empty? || words.all? { |word| title.downcase.include?(word) }

        Item.new(group: "Actions", kind: "Action", title: title, detail: nil, path: routes.public_send(route))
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

    # Every word typed must appear in the name, in any case.
    def name_matches(scope, model)
      words.reduce(scope) do |narrowed, word|
        narrowed.where(model.arel_table[:name].matches("%#{model.sanitize_sql_like(word)}%", "\\"))
      end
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
