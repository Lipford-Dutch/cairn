# Copies a template project's structure into a new project: its boards and
# their columns (no cards), its active to-do lists with their groups and open
# to-dos, its published notes and messages (published again by the starter,
# with no one notified), its labels and its enabled tools. The starter must
# be on the template's team (a client sees only part of it) and change the new project; everything is made through
# the models, so the usual rules apply.
class Project::TemplateCloner
  def initialize(template, into:, by:)
    @template = template
    @project = into
    @by = by
  end

  def clone!
    access = Access.new(@by)
    raise NotAllowed, "you cannot use that template" unless access.team_on?(@template)
    access.change!(@project)

    Project.transaction do
      @project.update!(enabled_tools: @template.enabled_tools)
      copy_labels
      copy_boards
      copy_todo_lists
      copy_writings(access)
    end
    @project
  end

  private
    def copy_labels
      @template.labels.by_name.each do |label|
        @project.labels.create!(name: label.name, color: label.color)
      end
    end

    def copy_boards
      Board.where(project: @template).by_name.includes(:columns).each do |board|
        copy = Board.new(project: @project, created_by: @by, name: board.name)
        board.columns.each { |column| copy.columns.build(name: column.name, position: column.position) }
        copy.save!
      end
    end

    def copy_todo_lists
      TodoList.where(project: @template).active.ordered.includes(:todo_groups, :todos).each do |list|
        copy = TodoList.start(project: @project, by: @by, name: list.name)
        raise ActiveRecord::RecordInvalid, copy unless copy.persisted?

        groups = list.todo_groups.to_h { |group| [ group.id, TodoGroup.start(todo_list: copy, by: @by, name: group.name).id ] }
        list.todos.reject { |todo| todo.completed? || todo.trashed? }.each do |todo|
          copy.add_todo(by: @by, title: todo.title, notes: plain_html(todo.notes), due_on: nil,
            todo_group_id: groups[todo.todo_group_id], recurrence_rule: todo.recurrence_rule)
        end
      end
    end

    def copy_writings(access)
      access.readable(@template.notes).published.ordered.each do |note|
        Note.write(project: @project, by: @by, title: note.title, body: plain_html(note.body)).tap { |copy| copy.save! unless copy.persisted? }
      end
      access.readable(@template.messages).published.order(:published_at, :id).each do |message|
        Message.write(project: @project, by: @by, title: message.title, body: plain_html(message.body),
          category: message.category, notify_member_ids: []).tap { |copy| copy.save! unless copy.persisted? }
      end
    end

    # The text's markup without its attachments: files and mentions belong to
    # the template's project and are not carried across.
    def plain_html(rich_text)
      return nil if rich_text.blank?

      fragment = Nokogiri::HTML5.fragment(rich_text.body.to_html)
      fragment.css("action-text-attachment, figure").each { |node| node.replace(node.text.to_s.strip) }
      fragment.to_html.presence
    end
end
