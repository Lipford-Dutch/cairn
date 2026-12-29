module Cairn
  class AgentApi
    # The JSON an agent reads: plain hashes with ids, names and plain text.
    # Formatted text goes out as plain text and comes in as Markdown or plain
    # text (see .html); paths are relative to the install. When CAIRN_URL is
    # set, each path also comes as an absolute address (url beside path,
    # download_url beside download_path). A project link's and a calendar
    # event's url is where it points, so theirs in Cairn is web_url.
    module Shapes
      extend self

      # Grows with every change to the record itself, so a caller can say which
      # version it read (Cairn::Operation) and be refused if it is old.
      def lock_version(record)
        (record.updated_at.to_r * 1_000_000).to_i
      end

      def project(project)
        { id: project.id, name: project.name, description: project.description, archived: project.archived? }
      end

      # A project home: its boards with their columns and cards, its to-do
      # lists, and its latest messages and notes the agent can see.
      def project_detail(project, access)
        client = access.client_on?(project)
        boards = Board.active.where(project: project).by_name.includes(columns: { active_cards: [ { assignees: :owned_by }, :steps, :labels ] })
        lists = TodoList.active.where(project: project).ordered.includes(:todos)
        lists = lists.where(visible_to_clients: true) if client
        messages = access.readable(project.messages).published.newest_first.includes(:author).limit(20)
        notes = access.readable(project.notes).published.ordered.limit(50)
        # A client is shown the boards with a card shown to them, not every board's name.
        boards = boards.select { |board| board.columns.any? { |column| column.active_cards.any?(&:visible_to_clients?) } } if client
        milestones = client ? [] : project.milestones.ordered.to_a
        milestone_progress = Milestone.progress_for(milestones)
        project(project).merge(
          lock_version: lock_version(project),
          **at(url_helpers.project_path(project)),
          members: project.members.active.includes(:owned_by).by_name.map { |member| member(member) },
          milestones: milestones.map { |m| milestone(m, progress: milestone_progress[m.id]) },
          boards: boards.map { |board| board(board, client: client) },
          todo_lists: lists.map { |list| todo_list(list, access: access) },
          messages: messages.map { |message| { id: message.id, title: message.title, author: member(message.author), published_at: message.published_at } },
          notes: notes.map { |note| { id: note.id, title: note.title } }
        )
      end

      # A client's pages name only the columns their cards are in.
      def board(board, client: false)
        columns = client ? board.columns.select { |column| column.active_cards.any?(&:visible_to_clients?) } : board.columns
        finishing = board.finishing_column
        {
          id: board.id, name: board.name, archived: board.archived?,
          finishing_column_id: (finishing.id if finishing && (!client || columns.include?(finishing))),
          columns: columns.map do |column|
            cards = client ? column.active_cards.select(&:visible_to_clients?) : column.active_cards
            { id: column.id, name: column.name, position: column.position,
              cards: cards.map { |card| card_tile(card).merge(client ? { milestone_id: nil } : {}) } }
          end
        }
      end

      def board_line(board)
        { type: "board", id: board.id, name: board.name, project: project(board.project), archived: board.archived?,
          finishing_column_id: board.finishing_column&.id, lock_version: lock_version(board),
          **at(url_helpers.project_board_path(board.project, board)) }
      end

      def board_detail(board)
        columns = board.columns.includes(active_cards: [ { assignees: :owned_by }, :steps, :labels ])
        board_line(board).merge(columns: columns.map do |column|
          { id: column.id, name: column.name, position: column.position, cards: column.active_cards.map { |card| card_tile(card) } }
        end)
      end

      def column(column)
        { type: "column", id: column.id, board_id: column.board_id, name: column.name, position: column.position }
      end

      def label(label)
        { type: "label", id: label.id, name: label.name, color: label.color }
      end

      def milestone_ref(milestone)
        return unless milestone

        { id: milestone.id, name: milestone.name, due_on: milestone.due_on }
      end

      # The milestone a card or a to-do list is on. Milestones are the team's:
      # a client is told of none.
      def milestone_of(record, access:, only_id: false)
        shown = !access.client_on?(record.project)
        id = { milestone_id: (record.milestone_id if shown) }
        only_id ? id : id.merge(milestone: (milestone_ref(record.milestone) if shown))
      end

      def milestone(milestone, progress: nil)
        prog = progress || milestone.progress
        {
          type: "milestone", id: milestone.id, name: milestone.name, due_on: milestone.due_on,
          project: project(milestone.project),
          done: prog.done, total: prog.total, percent: prog.percent,
          cards_done: prog.cards_done, cards_total: prog.cards_total,
          todos_done: prog.todos_done, todos_total: prog.todos_total,
          lock_version: lock_version(milestone),
          **at(url_helpers.project_milestone_path(milestone.project, milestone))
        }
      end

      def milestone_detail(milestone, access:)
        cards = milestone.cards.active.joins(:board).where(boards: { archived_at: nil })
          .includes(:column, board: :project)
        lists = milestone.todo_lists.active.ordered.includes(:todos)
        milestone(milestone).merge(
          cards: cards.map { |card| card_summary(card, access: access) },
          todo_lists: lists.map { |list| todo_list(list, access: access) }
        )
      end

      def todo_group(group)
        { type: "todo_group", id: group.id, todo_list_id: group.todo_list_id, name: group.name, position: group.position }
      end

      def todo_list_line(list, access:)
        { type: "todo_list", id: list.id, name: list.name, project: project(list.project), archived: list.archived?,
          **milestone_of(list, access: access, only_id: true), lock_version: lock_version(list), **at(url_helpers.project_todo_list_path(list.project, list)) }
      end

      def folder(folder)
        { type: "folder", id: folder.id, project_id: folder.project_id, parent_id: folder.parent_id, name: folder.name }
      end

      def file_line(file)
        { type: "project_file", id: file.id, title: file.title, filename: file.filename, byte_size: file.byte_size, folder_id: file.folder_id,
          created_at: file.created_at, **at(download_path(file), path_key: :download_path, as: :download_url), **at(url_helpers.project_project_file_path(file.project, file)) }
      end

      def link_line(link)
        { type: "project_link", id: link.id, title: link.title, url: link.url, folder_id: link.folder_id, created_at: link.created_at,
          **at(url_helpers.project_project_link_path(link.project, link), as: :web_url) }
      end

      def writing_line(writing)
        { type: writing.class.name.underscore, id: writing.id, title: writing.title, author: member(writing.author), draft: writing.draft?,
          published_at: writing.published_at, lock_version: lock_version(writing), **at(url_helpers.polymorphic_path([ writing.project, writing ])) }
      end

      def calendar_event_line(event)
        { type: "calendar_event", id: event.id, title: event.title, starts_at: event.starts_at, ends_at: event.ends_at, all_day: event.all_day?,
          recurrence_rule: event.recurrence_rule, **at(url_helpers.project_calendar_event_path(event.project, event), as: :web_url) }
      end

      def note_revision(revision)
        { type: "note_revision", id: revision.id, note_id: revision.note_id, title: revision.title, body: revision.body_plain,
          editor: revision.editor && member(revision.editor), created_at: revision.created_at }
      end

      def github_link(link)
        { type: "github_link", id: link.id, card_id: link.card_id, kind: link.kind, url: link.url, state: link.state, ci_status: link.ci_status }
      end

      def trash_entry(entry)
        { type: entry.kind, id: entry.record.id, title: entry.title, trashed_at: entry.trashed_at,
          trashed_by: entry.trashed_by && member(entry.trashed_by), deleted_for_good_at: entry.expires_at }
      end

      # One thing that happened, on the pull feed. via names the personal
      # token a person acted through.
      def event(event, access)
        actor = event.actor_for(access)
        item = event.eventable
        { id: event.id, action: event.action, created_at: event.created_at, detail: event.detail, project: project(event.project),
          actor: actor && member(actor), via: actor && event.via && "#{actor.display_name} · via #{event.via}",
          assignee: event.assignee && member(event.assignee), work_request_id: event.work_request_id,
          blocker: event.blocker && { type: "card", id: event.blocker_id, title: event.blocker.title },
          item: { type: event.eventable_type.underscore, id: item.id, title: item.title,
            **at(url_helpers.polymorphic_path([ event.project, item ])) } }
      end

      # A card, to-do, message or note as Markdown, with its comments.
      def markdown(item)
        comments = item.comments_for_display.map do |comment|
          "### #{member(comment.author)[:name]}, #{comment.created_at.iso8601}\n\n#{MarkdownExport.from_html(comment.body&.body&.to_html)}"
        end
        text = MarkdownExport.new(item).to_markdown
        comments.any? ? "#{text}\n## Comments\n\n#{comments.join("\n\n")}\n" : text
      end

      def todo_list(list, access:)
        done, total = list.progress.done, list.progress.total
        { id: list.id, name: list.name, **milestone_of(list, access: access, only_id: true), done: done, total: total,
          open_todos: list.open_todos.map { |todo| { id: todo.id, title: todo.title, due_on: todo.due_on } } }
      end

      # A to-do list with every to-do on it, open ones in order then completed
      # ones, most recently completed first.
      def todo_list_detail(list, access:)
        list.todos.includes(:completed_by).load
        { type: "todo_list", id: list.id, name: list.name, project: project(list.project), archived: list.archived?,
          **milestone_of(list, access: access),
          lock_version: lock_version(list), groups: list.todo_groups.map { |group| { id: group.id, name: group.name } },
          done: list.progress.done, total: list.progress.total,
          open_todos: list.open_todos.map { |todo| todo_line(todo) },
          completed_todos: list.completed_todos.map { |todo| todo_line(todo) },
          **at(url_helpers.project_todo_list_path(list.project, list)) }
      end

      def todo_line(todo)
        { id: todo.id, title: todo.title, due_on: todo.due_on, position: todo.position, group_id: todo.todo_group_id, completed: todo.completed?,
          completed_at: todo.completed_at, completed_by: todo.completed_by && member(todo.completed_by) }
      end

      # One card with everything an agent needs to work on it, including the
      # board's columns, so it can be moved. A client is told only of the cards
      # around it that are shown to clients, and of the column it is in.
      def card(card, access:)
        columns = access.client_on?(card.project) ? [ card.column ] : card.board.columns
        card_summary(card, access: access).merge(
          description: text(card.description),
          milestone: milestone_of(card, access: access)[:milestone],
          recurrence_rule: card.recurrence_rule, on_hold: card.on_hold?, on_hold_reason: card.on_hold_reason,
          board: { id: card.board_id, name: card.board.name },
          columns: columns.map { |column| { id: column.id, name: column.name } },
          assignees: card.assignees.includes(:owned_by).map { |member| member(member) },
          labels: labels(card),
          steps: card.steps.includes(:assignee).map { |step| step(step) },
          **dependencies(card, access: access),
          work: agent_work(card, access: access),
          comments: comments(card),
          attachments: attachments(card, card.comments)
        )
      end

      # What the card waits on and what waits on it, leaving out cards in the
      # trash and any the reader may not see, which blocked must not hint at
      # either; blocked while any it waits on is unfinished.
      def dependencies(card, access:)
        blockers, blocking = card.blockers_with_state(seen_by: access), card.blocking_with_state(seen_by: access)
        { blocked: blockers.any? { |_other, finished| !finished }, blocked_by: blockers.map { |other, finished| card_ref(other, finished) },
          blocking: blocking.map { |other, finished| card_ref(other, finished) } }
      end

      def card_ref(card, finished)
        { id: card.id, title: card.title, column: { id: card.column_id, name: card.column.name }, finished: finished,
          **at(url_helpers.project_card_path(card.project, card)) }
      end

      def card_tile(card)
        done, total = card.progress
        { id: card.id, title: card.title, position: card.position, due_on: card.due_on, priority: card.priority,
          milestone_id: card.milestone_id,
          assignees: card.assignees.map { |member| member(member) }, labels: labels(card),
          steps_done: done, steps_total: total }
      end

      def card_summary(card, access:)
        { type: "card", id: card.id, title: card.title, project: project(card.project),
          column: { id: card.column_id, name: card.column.name }, position: card.position,
          due_on: card.due_on, priority: card.priority, **milestone_of(card, access: access, only_id: true), archived: card.archived?, lock_version: lock_version(card), **at(url_helpers.project_card_path(card.project, card)) }
      end

      # The agent work on a card or to-do, as its page shows it: for each agent
      # assigned, what is unfinished and the latest since it was assigned. The
      # whole request is read with read_work. It is the team's: a client is
      # told of none, as on the page.
      def agent_work(item, access:)
        return [] if access.client_on?(item.project)

        item.agent_work.flat_map do |agent, requests|
          requests.map do |request|
            { id: request.id, status: request.status, agent: member(agent),
              requested_by: member(request.requested_by), requested_at: request.created_at,
              started_at: request.started_at, ended_at: request.ended_at, reason: request.reason,
              cancelled_by: request.cancelled_by && member(request.cancelled_by) }
          end
        end
      end

      def step(step)
        { id: step.id, card_id: step.card_id, title: step.title, position: step.position, completed: step.completed?,
          due_on: step.due_on, assignee: step.assignee && member(step.assignee) }
      end

      def todo(todo, access:)
        todo_summary(todo).merge(
          notes: text(todo.notes),
          todo_group_id: todo.todo_group_id, recurrence_rule: todo.recurrence_rule, on_hold: todo.on_hold?, on_hold_reason: todo.on_hold_reason,
          assignees: todo.assignees.includes(:owned_by).map { |member| member(member) },
          completed_by: todo.completed_by && member(todo.completed_by),
          work: agent_work(todo, access: access),
          comments: comments(todo),
          attachments: attachments(todo, todo.comments)
        )
      end

      def todo_summary(todo)
        { type: "todo", id: todo.id, title: todo.title, project: project(todo.project),
          todo_list: { id: todo.todo_list_id, name: todo.todo_list.name },
          due_on: todo.due_on, completed: todo.completed?, lock_version: lock_version(todo), **at(url_helpers.project_todo_path(todo.project, todo)) }
      end

      # A message or a note.
      def writing(writing)
        type = writing.class.name.underscore
        { type: type, id: writing.id, title: writing.title, project: project(writing.project),
          author: member(writing.author), draft: writing.draft?, published_at: writing.published_at,
          lock_version: lock_version(writing), category: writing.try(:category), pinned: (writing.pinned? if writing.is_a?(Message)),
          folder_id: writing.try(:folder_id),
          body: text(writing.body), comments: comments(writing), attachments: attachments(writing, writing.comments),
          **at(url_helpers.polymorphic_path([ writing.project, writing ])) }
      end

      def comment(comment)
        { type: "comment", id: comment.id, lock_version: lock_version(comment), author: member(comment.author), body: text(comment.body), created_at: comment.created_at,
          edited: comment.edited? }
      end

      def check_in(check_in, for_member: nil)
        current_date = check_in.current_asked_on
        latest_answers = check_in.answers.select { |answer| answer.asked_on == current_date }
        {
          type: "check_in",
          id: check_in.id,
          lock_version: lock_version(check_in),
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
          **at(url_helpers.project_check_in_path(check_in.project, check_in))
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
          **at(url_helpers.project_check_in_path(answer.project, answer.check_in, anchor: ActionView::RecordIdentifier.dom_id(answer)))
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
          folder_id: file.folder_id,
          lock_version: lock_version(file),
          **at(download_path(file), path_key: :download_path, as: :download_url),
          project: project(file.project),
          uploaded_by: member(file.uploaded_by),
          comments: comments(file),
          created_at: file.created_at,
          **at(url_helpers.project_project_file_path(file.project, file))
        }
      end

      def project_link(link)
        {
          type: "project_link",
          id: link.id,
          title: link.title,
          url: link.url,
          description: link.description.to_s,
          folder_id: link.folder_id,
          lock_version: lock_version(link),
          project: project(link.project),
          created_by: member(link.created_by),
          comments: comments(link),
          created_at: link.created_at,
          **at(url_helpers.project_project_link_path(link.project, link), as: :web_url)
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
          recurrence_until: event.recurrence_until,
          lock_version: lock_version(event),
          project: project(event.project),
          created_by: member(event.created_by),
          attendees: event.attendees.includes(:owned_by).map { |m| member(m) },
          comments: comments(event),
          **at(url_helpers.project_calendar_event_path(event.project, event), as: :web_url)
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
          **at(url_helpers.polymorphic_path([ item.project, item ]))
        }
      end

      # Says whose an agent is, so a reader never mistakes it for its owner.
      def member(member)
        { id: member.id, name: member.display_name, kind: member.kind }
      end

      # GFM parser that treats raw HTML tags as plain text (so angle brackets
      # like "<the plates>" or "<script>" are escaped, never emitted as raw HTML)
      # while preserving tables, fenced code blocks, lists, and links.
      class MarkdownParser < Kramdown::Parser::GFM
        def initialize(source, options)
          super
          @block_parsers.delete(:block_html)
          @span_parsers.delete(:span_html)
          @span_parsers.delete(:smart_quotes)
          @span_parsers.delete(:typographic_syms)
        end

        def configure_parser
          super
          # Table cell splitting explicitly invokes :span_html alongside :codespan.
          @parsers[:span_html] = self.class.parser(:span_html)
        end

        # Takes the "<" as plain text. It must move the scanner on: the caller
        # counts a span parser as having handled the character whatever it
        # answers, so standing still here loops for good.
        def parse_span_html
          add_text(@src.getch)
        end
      end

      MARKDOWN_OPTIONS = Kramdown::Options.merge(
        input: "GFM",
        hard_wrap: true,
        auto_ids: false,
        syntax_highlighter: nil
      ).freeze

      # Seconds a text may take to read as Markdown. Ordinary text takes a few
      # milliseconds; a parser bug must cost one request a refusal, never a
      # server thread for good.
      mattr_accessor :markdown_time_limit, default: 3

      # Markdown or plain text from an agent as safe formatted text for Action
      # Text. Raises Invalid (422) when it takes longer than the limit.
      def html(text)
        return if text.nil?

        source = text.to_s.strip
        return "" if source.empty?

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        rendered = Timeout.timeout(Shapes.markdown_time_limit) do
          root, = MarkdownParser.parse(source, MARKDOWN_OPTIONS)
          Kramdown::Converter::Html.convert(root, MARKDOWN_OPTIONS).first
        end
        fragment = Loofah.html5_fragment(rendered)
        fragment.css("pre > code").each do |code|
          if (lang = code["class"].to_s[/\blanguage-([A-Za-z0-9_+-]+)\b/, 1])
            code.parent["data-language"] = lang
          end
        end
        fragment.scrub!(FormattedText::Scrubber.new).to_html.strip
      rescue StandardError => error
        # Cut off part way, the reader can end in an error of its own.
        if error.is_a?(Timeout::Error) || (started && Process.clock_gettime(Process::CLOCK_MONOTONIC) - started >= Shapes.markdown_time_limit)
          raise Invalid, "the text took too long to read as Markdown; send it shorter, or in parts"
        end
        raise unless error.is_a?(Kramdown::Error)

        raise Invalid, "the text could not be read as Markdown; its lists or quotes may be nested too deep"
      end

      private
        # A path, and its absolute address when this install's is known.
        def at(path, as: :url, path_key: :path)
          base = Cairn::Deployment.base_url
          base ? { path_key => path, as => "#{base}#{path}" } : { path_key => path }
        end

        def download_path(file)
          "/api/files/#{file.id}/download"
        end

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
