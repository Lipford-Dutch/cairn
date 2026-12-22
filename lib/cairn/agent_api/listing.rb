module Cairn
  class AgentApi
    # The lists in a project, a page at a time (see Page).
    module Listing
      TYPES = %w[ boards cards todo_lists todos messages notes folders files links calendar_events labels milestones members
        addable_members trash ].freeze
      # Seen by a client only as what they are shown; the rest are the team's.
      CLIENT_TYPES = %w[ cards todo_lists todos messages notes files links ].freeze

      def list_items(type:, project_id:, limit: nil, cursor: nil)
        type = Input.choice("type", type, TYPES) or raise Invalid, "type is required"
        project = find("project", project_id)
        raise ActiveRecord::RecordNotFound if access.client_on?(project) && CLIENT_TYPES.exclude?(type)

        page = { limit: limit, cursor: cursor }
        case type
        when "boards" then Page.of(Board.where(project: project), **page) { |board| Shapes.board_line(board) }
        when "cards" then Page.of(Card.not_trashed.in_project(project), keep: seen, **page) { |card| Shapes.card_summary(card, access: access) }
        when "todo_lists" then Page.of(TodoList.where(project: project), keep: seen, **page) { |list| Shapes.todo_list_line(list, access: access) }
        when "todos" then Page.of(Todo.not_trashed.in_project(project), keep: seen, **page) { |todo| Shapes.todo_summary(todo) }
        when "messages" then list_writings(project.messages, page)
        when "notes" then list_writings(project.notes, page)
        when "folders" then Page.of(project.folders, **page) { |folder| Shapes.folder(folder) }
        when "files" then Page.of(project.project_files.not_trashed, keep: seen, order: :desc, **page) { |file| Shapes.file_line(file) }
        when "links" then Page.of(project.project_links.not_trashed, keep: seen, order: :desc, **page) { |link| Shapes.link_line(link) }
        when "calendar_events" then Page.of(project.calendar_events, **page) { |event| Shapes.calendar_event_line(event) }
        when "labels" then Page.of(project.labels, **page) { |label| Shapes.label(label) }
        when "milestones" then Page.of(project.milestones, **page) { |milestone| Shapes.milestone(milestone) }
        when "members" then list_members(project, page)
        when "addable_members" then list_addable(project)
        when "trash" then list_trash(project)
        end
      end

      private
        def seen
          ->(record) { access.see?(record) }
        end

        def list_writings(scope, page)
          Page.of(access.readable(scope.not_trashed), order: :desc, **page) { |writing| Shapes.writing_line(writing) }
        end

        def list_members(project, page)
          Page.of(project.memberships.includes(member: :owned_by), **page) do |membership|
            Shapes.member(membership.member).merge(role: membership.role)
          end
        end

        # Whole, not paged: short lists put together from several tables.
        def list_addable(project)
          access.change!(project)
          { data: project.addable_members(by: agent).map { |member| Shapes.member(member) }, next_cursor: nil }
        end

        def list_trash(project)
          { data: TrashBin.new(project, agent).entries.map { |entry| Shapes.trash_entry(entry) }, next_cursor: nil }
        end
    end
  end
end
