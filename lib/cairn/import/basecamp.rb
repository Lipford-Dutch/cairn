require "json"

# Imports a Basecamp project JSON export bundle into a new Cairn project inside
# a single transaction. Accepts either Cairn's clean documented JSON schema or
# common Basecamp 3/4 API JSON object/array shapes.
#
# All HTML bodies pass through FormattedText::Cleaning (via the models and
# explicit cleaning), size caps are enforced, and invalid external URLs are
# skipped rather than stored.
module Cairn
  module Import
    class Basecamp
      MAX_BYTES = 10.megabytes
      MAX_BOARDS = 50
      MAX_COLUMNS = 50
      MAX_CARDS_PER_COLUMN = 500
      MAX_STEPS_PER_CARD = 200
      MAX_TODO_LISTS = 200
      MAX_TODOS_PER_LIST = 1_000
      MAX_MESSAGES = 2_000
      MAX_NOTES = 2_000
      MAX_EVENTS = 2_000
      MAX_COMMENTS_PER_ITEM = 200

      class Error < StandardError; end

      Result = ::Data.define(:project, :boards, :cards, :todo_lists, :todos, :messages, :notes, :events, :comments) do
        def summary
          "Created project \"#{project.name}\": #{boards} boards, #{cards} cards, " \
            "#{todo_lists} to-do lists, #{messages} messages, #{notes} #{"doc".pluralize(notes)}, #{events} events"
        end
      end

      def self.import(source, owner:)
        new(source, owner: owner).import
      end

      def initialize(source, owner:)
        @source = source
        @owner = owner
        @counts = Hash.new(0)
      end

      def import
        validate_owner!
        data = parse_source(@source)
        raise Error, "import JSON must be an object" unless data.is_a?(Hash)

        project_meta = data["project"].is_a?(Hash) ? data["project"] : data
        project_name = clean_title(project_meta["name"] || project_meta["title"], max: 100)
        raise Error, "project name is required in the import JSON" if project_name.blank?

        project_description = clean_plain(project_meta["description"], max: 2_000)

        project = nil
        ActiveRecord::Base.transaction do
          project = Project.start(by: @owner, name: project_name, description: project_description)
          raise Error, project.errors.full_messages.to_sentence unless project.persisted?

          @cleaner = FormattedText::Cleaning.new(project)
          import_boards(project, extract_array(data, "card_tables", "boards"))
          import_todo_lists(project, extract_array(data, "todolists", "todo_lists"))
          import_messages(project, extract_messages(data))
          import_notes(project, extract_notes(data))
          import_events(project, extract_events(data))
        end

        Result.new(
          project: project,
          boards: @counts[:boards],
          cards: @counts[:cards],
          todo_lists: @counts[:todo_lists],
          todos: @counts[:todos],
          messages: @counts[:messages],
          notes: @counts[:notes],
          events: @counts[:events],
          comments: @counts[:comments]
        )
      rescue ActiveRecord::RecordInvalid => e
        raise Error, e.record.errors.full_messages.to_sentence
      end

      private
        def validate_owner!
          raise Error, "an active person is required as the import owner" unless @owner.is_a?(Member) && @owner.active? && @owner.person?
        end

        def parse_source(source)
          raw = case source
          when Hash
            return source.deep_stringify_keys
          when String
            source
          when Pathname
            raise Error, "file not found: #{source}" unless source.file?
            raise Error, "import file exceeds the 10 MB limit" if source.size > MAX_BYTES
            source.read
          else
            if source.respond_to?(:read)
              source.read(MAX_BYTES + 1).to_s
            else
              raise Error, "unsupported import source"
            end
          end

          raise Error, "import file is empty" if raw.blank?
          raise Error, "import file exceeds the 10 MB limit" if raw.bytesize > MAX_BYTES

          JSON.parse(raw)
        rescue JSON::ParserError => e
          raise Error, "invalid JSON: #{e.message}"
        end

        def extract_array(hash, *keys)
          keys.each do |key|
            value = hash[key]
            return value if value.is_a?(Array)
            return [ value ] if value.is_a?(Hash) && (value["lists"].is_a?(Array) || value["columns"].is_a?(Array))
          end
          []
        end

        def extract_messages(data)
          return data["messages"] if data["messages"].is_a?(Array)
          return data.dig("message_board", "messages") if data.dig("message_board", "messages").is_a?(Array)

          []
        end

        def extract_notes(data)
          return data["notes"] if data["notes"].is_a?(Array)
          return data["documents"] if data["documents"].is_a?(Array)
          return data.dig("vault", "documents") if data.dig("vault", "documents").is_a?(Array)

          []
        end

        def extract_events(data)
          return data["events"] if data["events"].is_a?(Array)
          return data["schedule_entries"] if data["schedule_entries"].is_a?(Array)
          return data.dig("schedule", "entries") if data.dig("schedule", "entries").is_a?(Array)

          []
        end

        def import_boards(project, raw_boards)
          raw_boards.first(MAX_BOARDS).each do |raw_board|
            next unless raw_board.is_a?(Hash)

            board_name = clean_title(raw_board["name"] || raw_board["title"], max: 100) || "Imported board"
            board = Board.new(project: project, created_by: @owner, name: board_name)

            raw_columns = raw_board["columns"].is_a?(Array) ? raw_board["columns"] : Array(raw_board["lists"])
            if raw_columns.empty?
              Board::DEFAULT_COLUMNS.each_with_index { |col, i| board.columns.build(name: col, position: i) }
            else
              raw_columns.first(MAX_COLUMNS).each_with_index do |raw_col, index|
                next unless raw_col.is_a?(Hash)

                col_name = clean_title(raw_col["name"] || raw_col["title"], max: 60) || "Column #{index + 1}"
                board.columns.build(name: col_name, position: index)
              end
              board.columns.build(name: "To do", position: 0) if board.columns.empty?
            end
            board.save!
            @counts[:boards] += 1

            columns_by_index = board.columns.ordered.to_a
            raw_columns.first(MAX_COLUMNS).each_with_index do |raw_col, col_index|
              next unless raw_col.is_a?(Hash)

              column = columns_by_index[col_index]
              next unless column

              import_cards(column, Array(raw_col["cards"]))
            end
          end
        end

        def import_cards(column, raw_cards)
          raw_cards.first(MAX_CARDS_PER_COLUMN).each do |raw_card|
            next unless raw_card.is_a?(Hash)

            title = clean_title(raw_card["title"] || raw_card["name"], max: 200)
            next if title.blank?

            card = column.add_card(by: @owner, title: title)
            next unless card.persisted?

            description = sanitize_html(raw_card["description"] || raw_card["content"], max: Writing::MAX_LENGTH)
            due_on = parse_date(raw_card["due_on"])
            if description.present? || due_on
              card.revise(by: @owner, description: description.presence, due_on: due_on)
            end

            Array(raw_card["steps"]).first(MAX_STEPS_PER_CARD).each do |raw_step|
              next unless raw_step.is_a?(Hash)

              step_title = clean_title(raw_step["title"] || raw_step["name"], max: 200)
              next if step_title.blank?

              step = card.add_step(by: @owner, title: step_title, due_on: parse_date(raw_step["due_on"]))
              step.complete!(by: @owner) if step.persisted? && raw_step["completed"] == true
            end

            import_comments(card, Array(raw_card["comments"]))
            @counts[:cards] += 1
          end
        end

        def import_todo_lists(project, raw_lists)
          raw_lists.first(MAX_TODO_LISTS).each do |raw_list|
            next unless raw_list.is_a?(Hash)

            name = clean_title(raw_list["name"] || raw_list["title"], max: 100)
            next if name.blank?

            list = TodoList.start(project: project, by: @owner, name: name)
            next unless list.persisted?

            @counts[:todo_lists] += 1

            Array(raw_list["todos"]).first(MAX_TODOS_PER_LIST).each do |raw_todo|
              next unless raw_todo.is_a?(Hash)

              title = clean_title(raw_todo["title"] || raw_todo["content"], max: 200)
              next if title.blank?

              notes = sanitize_html(raw_todo["notes"] || raw_todo["description"], max: Writing::MAX_LENGTH)
              todo = list.add_todo(
                by: @owner,
                title: title,
                notes: notes.presence,
                due_on: parse_date(raw_todo["due_on"])
              )
              next unless todo.persisted?

              todo.complete!(by: @owner) if raw_todo["completed"] == true
              import_comments(todo, Array(raw_todo["comments"]))
              @counts[:todos] += 1
            end
          end
        end

        def import_messages(project, raw_messages)
          raw_messages.first(MAX_MESSAGES).each do |raw_msg|
            next unless raw_msg.is_a?(Hash)

            title = clean_title(raw_msg["title"] || raw_msg["subject"], max: 200)
            next if title.blank?

            body = sanitize_html(raw_msg["body"] || raw_msg["content"], max: Writing::MAX_LENGTH)
            category = raw_msg["category"].to_s.strip.downcase
            category = nil unless Message::CATEGORIES.include?(category)

            message = Message.write(
              project: project,
              by: @owner,
              title: title,
              body: body.presence,
              category: category,
              notify_member_ids: []
            )
            next unless message.persisted?

            import_comments(message, Array(raw_msg["comments"]))
            @counts[:messages] += 1
          end
        end

        def import_notes(project, raw_notes)
          raw_notes.first(MAX_NOTES).each do |raw_note|
            next unless raw_note.is_a?(Hash)

            title = clean_title(raw_note["title"] || raw_note["name"], max: 200)
            next if title.blank?

            body = sanitize_html(raw_note["body"] || raw_note["content"], max: Writing::MAX_LENGTH)
            note = Note.write(project: project, by: @owner, title: title, body: body.presence)
            next unless note.persisted?

            import_comments(note, Array(raw_note["comments"]))
            @counts[:notes] += 1
          end
        end

        def import_events(project, raw_events)
          raw_events.first(MAX_EVENTS).each do |raw_event|
            next unless raw_event.is_a?(Hash)

            title = clean_title(raw_event["title"] || raw_event["summary"], max: 200)
            starts_at = parse_time(raw_event["starts_at"])
            next if title.blank? || starts_at.nil?

            ends_at = parse_time(raw_event["ends_at"])
            ends_at = starts_at + 1.hour if ends_at.nil? || ends_at < starts_at

            raw_url = raw_event["url"].to_s.strip
            url = ProjectLink.web_address?(raw_url) ? raw_url : nil

            event = CalendarEvent.schedule(
              project: project,
              by: @owner,
              title: title,
              description: sanitize_html(raw_event["description"] || raw_event["content"], max: Writing::MAX_LENGTH).presence,
              starts_at: starts_at,
              ends_at: ends_at,
              all_day: raw_event["all_day"] == true,
              location: clean_plain(raw_event["location"], max: 200),
              url: url
            )
            next unless event.persisted?

            @counts[:events] += 1
          end
        end

        def import_comments(record, raw_comments)
          raw_comments.first(MAX_COMMENTS_PER_ITEM).each do |raw_comment|
            next unless raw_comment.is_a?(Hash)

            body = sanitize_html(raw_comment["body"] || raw_comment["content"], max: Comment::MAX_LENGTH)
            next if body.blank?

            comment = record.comment(by: @owner, body: body)
            @counts[:comments] += 1 if comment.persisted?
          end
        end

        def sanitize_html(raw, max:)
          return "" if raw.blank?

          html = raw.to_s
          cleaned = @cleaner.clean(ActionText::Content.new(html))
          plain = ActionText::Content.new(cleaned).to_plain_text.squish
          return "" if plain.blank?

          if plain.length > max || cleaned.bytesize > max * 10
            "<p>#{ERB::Util.html_escape(plain.first(max))}</p>"
          else
            cleaned
          end
        end

        def clean_title(value, max:)
          value.to_s.squish.first(max).presence
        end

        def clean_plain(value, max:)
          value.to_s.strip.first(max).presence
        end

        def parse_date(value)
          return nil if value.blank?

          Date.iso8601(value.to_s.first(10))
        rescue ArgumentError
          nil
        end

        def parse_time(value)
          return nil if value.blank?

          Time.zone.parse(value.to_s)
        rescue ArgumentError
          nil
        end
    end
  end
end
