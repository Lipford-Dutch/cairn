module Cairn
  class AgentApi
    # The JSON an agent reads: plain hashes with ids, names and plain text.
    # Formatted text goes out as plain text and comes in as plain text (see
    # .html); paths are relative to the install.
    module Shapes
      extend self

      def project(project)
        { id: project.id, name: project.name, description: project.description, archived: project.archived? }
      end

      # A project home: its boards with their columns and cards, its to-do
      # lists, and its latest messages and notes the agent can see.
      def project_detail(project, access)
        client = access.client_on?(project)
        boards = Board.where(project: project).by_name.includes(columns: { active_cards: [ { assignees: :owned_by }, :steps, :labels ] })
        lists = TodoList.active.where(project: project).ordered.includes(:todos)
        lists = lists.where(visible_to_clients: true) if client
        messages = access.readable(project.messages).published.newest_first.includes(:author).limit(20)
        notes = access.readable(project.notes).published.ordered.limit(50)
        project(project).merge(
          path: url_helpers.project_path(project),
          members: project.members.active.includes(:owned_by).by_name.map { |member| member(member) },
          boards: boards.map { |board| board(board, client: client) },
          todo_lists: lists.map { |list| todo_list(list) },
          messages: messages.map { |message| { id: message.id, title: message.title, author: member(message.author), published_at: message.published_at } },
          notes: notes.map { |note| { id: note.id, title: note.title } }
        )
      end

      def board(board, client: false)
        {
          id: board.id, name: board.name,
          columns: board.columns.map do |column|
            cards = client ? column.active_cards.select(&:visible_to_clients?) : column.active_cards
            { id: column.id, name: column.name, position: column.position,
              cards: cards.map { |card| card_tile(card) } }
          end
        }
      end

      def todo_list(list)
        done, total = list.progress.done, list.progress.total
        { id: list.id, name: list.name, done: done, total: total,
          open_todos: list.open_todos.map { |todo| { id: todo.id, title: todo.title, due_on: todo.due_on } } }
      end

      # A to-do list with every to-do on it, open ones in order then completed
      # ones, most recently completed first.
      def todo_list_detail(list)
        list.todos.includes(:completed_by).load
        { type: "todo_list", id: list.id, name: list.name, project: project(list.project), archived: list.archived?,
          done: list.progress.done, total: list.progress.total,
          open_todos: list.open_todos.map { |todo| todo_line(todo) },
          completed_todos: list.completed_todos.map { |todo| todo_line(todo) },
          path: url_helpers.project_todo_list_path(list.project, list) }
      end

      def todo_line(todo)
        { id: todo.id, title: todo.title, due_on: todo.due_on, position: todo.position, completed: todo.completed?,
          completed_at: todo.completed_at, completed_by: todo.completed_by && member(todo.completed_by) }
      end

      # One card with everything an agent needs to work on it, including the
      # board's columns, so it can be moved.
      def card(card)
        card_summary(card).merge(
          description: text(card.description),
          board: { id: card.board_id, name: card.board.name },
          columns: card.board.columns.map { |column| { id: column.id, name: column.name } },
          assignees: card.assignees.includes(:owned_by).map { |member| member(member) },
          labels: labels(card),
          steps: card.steps.includes(:assignee).map { |step| step(step) },
          comments: comments(card),
          attachments: attachments(card, card.comments)
        )
      end

      def card_tile(card)
        done, total = card.progress
        { id: card.id, title: card.title, position: card.position, due_on: card.due_on,
          assignees: card.assignees.map { |member| member(member) }, labels: labels(card),
          steps_done: done, steps_total: total }
      end

      def card_summary(card)
        { type: "card", id: card.id, title: card.title, project: project(card.project),
          column: { id: card.column_id, name: card.column.name }, position: card.position,
          due_on: card.due_on, archived: card.archived?, path: url_helpers.project_card_path(card.project, card) }
      end

      def step(step)
        { id: step.id, card_id: step.card_id, title: step.title, position: step.position, completed: step.completed?,
          due_on: step.due_on, assignee: step.assignee && member(step.assignee) }
      end

      def todo(todo)
        todo_summary(todo).merge(
          notes: text(todo.notes),
          assignees: todo.assignees.includes(:owned_by).map { |member| member(member) },
          completed_by: todo.completed_by && member(todo.completed_by),
          comments: comments(todo),
          attachments: attachments(todo, todo.comments)
        )
      end

      def todo_summary(todo)
        { type: "todo", id: todo.id, title: todo.title, project: project(todo.project),
          todo_list: { id: todo.todo_list_id, name: todo.todo_list.name },
          due_on: todo.due_on, completed: todo.completed?, path: url_helpers.project_todo_path(todo.project, todo) }
      end

      # A message or a note.
      def writing(writing)
        type = writing.class.name.underscore
        { type: type, id: writing.id, title: writing.title, project: project(writing.project),
          author: member(writing.author), draft: writing.draft?, published_at: writing.published_at,
          body: text(writing.body), comments: comments(writing), attachments: attachments(writing, writing.comments),
          path: url_helpers.polymorphic_path([ writing.project, writing ]) }
      end

      def comment(comment)
        { id: comment.id, author: member(comment.author), body: text(comment.body), created_at: comment.created_at,
          edited: comment.edited? }
      end

      def check_in(check_in, for_member: nil)
        current_date = check_in.current_asked_on
        latest_answers = check_in.answers.select { |answer| answer.asked_on == current_date }
        {
          id: check_in.id,
          project_id: check_in.project_id,
          question: check_in.question,
          frequency: check_in.frequency,
          days_of_week: check_in.days_of_week,
          ask_time: check_in.ask_time,
          timezone: check_in.timezone,
          schedule: check_in.schedule_summary,
          paused: check_in.paused?,
          last_asked_on: check_in.last_asked_on,
          next_ask_on: check_in.next_ask_on,
          current_asked_on: current_date,
          answered_current: for_member.present? && latest_answers.any? { |answer| answer.member_id == for_member.id },
          participants: check_in.active_participants.map { |person| member(person) },
          latest_answers: latest_answers.map { |answer| check_in_answer(answer) },
          path: url_helpers.project_check_in_path(check_in.project, check_in)
        }
      end

      def check_in_answer(answer)
        {
          type: "check_in_answer",
          id: answer.id,
          check_in_id: answer.check_in_id,
          project: project(answer.project),
          question: answer.check_in.question,
          asked_on: answer.asked_on,
          member: member(answer.member),
          body: text(answer.body),
          created_at: answer.created_at,
          updated_at: answer.updated_at,
          path: url_helpers.project_check_in_path(answer.project, answer.check_in, anchor: ActionView::RecordIdentifier.dom_id(answer))
        }
      end

      def project_file(file)
        {
          type: "project_file",
          id: file.id,
          title: file.title,
          description: file.description.to_s,
          filename: file.filename,
          content_type: file.file.attached? ? file.file.content_type : nil,
          byte_size: file.byte_size,
          project: project(file.project),
          uploaded_by: member(file.uploaded_by),
          comments: comments(file),
          created_at: file.created_at,
          path: url_helpers.project_project_file_path(file.project, file)
        }
      end

      def project_link(link)
        {
          type: "project_link",
          id: link.id,
          title: link.title,
          url: link.url,
          description: link.description.to_s,
          project: project(link.project),
          created_by: member(link.created_by),
          comments: comments(link),
          created_at: link.created_at,
          path: url_helpers.project_project_link_path(link.project, link)
        }
      end

      def calendar_event(event)
        {
          type: "calendar_event",
          id: event.id,
          title: event.title,
          description: text(event.description),
          starts_at: event.starts_at,
          ends_at: event.ends_at,
          all_day: event.all_day?,
          location: event.location,
          url: event.url,
          recurrence_rule: event.recurrence_rule,
          project: project(event.project),
          created_by: member(event.created_by),
          attendees: event.attendees.includes(:owned_by).map { |m| member(m) },
          comments: comments(event),
          path: url_helpers.project_calendar_event_path(event.project, event)
        }
      end

      # A search hit, with the matched words in **bold** and, for a step or a
      # comment, the item it is on (which read_item reads).
      def search_result(result)
        parent = result.parent
        item = parent || result.record
        {
          kind: result.kind, id: result.record.id, title: marked(result.title), excerpt: marked(result.excerpt),
          project: project(result.project),
          item: { type: item.class.name.underscore, id: item.id, title: item.title },
          path: url_helpers.polymorphic_path([ item.project, item ])
        }
      end

      # Says whose an agent is, so a reader never mistakes it for its owner.
      def member(member)
        { id: member.id, name: member.display_name, kind: member.kind }
      end

      # Plain text from an agent as formatted text: escaped, with blank lines
      # between paragraphs and single line breaks kept.
      def html(text)
        return if text.nil?

        text.to_s.strip.split(/\n{2,}/).map do |paragraph|
          "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", "<br>")}</p>"
        end.join
      end

      private
        def labels(card)
          card.labels.sort_by { |label| [ label.name.downcase, label.id ] }.map do |label|
            { id: label.id, name: label.name, color: label.color }
          end
        end

        def comments(item)
          item.comments_for_display.map { |comment| comment(comment) }
        end

        def text(rich_text)
          rich_text&.to_plain_text.to_s
        end

        # The files in an item's text and its comments' text.
        def attachments(item, comments)
          texts = [ item.formatted_text, *comments.map(&:formatted_text) ].compact
          texts.flat_map { |rich| rich.body&.attachables.to_a }.grep(ActiveStorage::Blob).uniq.map do |blob|
            { filename: blob.filename.to_s, content_type: blob.content_type, byte_size: blob.byte_size }
          end
        end

        def marked(text)
          text.to_s.gsub(SearchEntry::MARK_START, "**").gsub(SearchEntry::MARK_END, "**")
        end

        def url_helpers
          Rails.application.routes.url_helpers
        end
    end
  end
end
