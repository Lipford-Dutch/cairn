module Cairn
  class AgentApi
    # Boards, their columns, a project's labels and its hill chart.
    module Boards
      def create_board(project_id:, name:)
        board = Board.start(project: find("project", project_id), by: agent, name: Input.text("name", name, required: true))
        invalid!(board) unless board.persisted?
        Shapes.board_detail(board)
      end

      def rename_board(board_id:, name:)
        board = find("board", board_id)
        board.rename(by: agent, name: Input.text("name", name, required: true)) || invalid!(board)
        Shapes.board_detail(board)
      end

      def add_column(board_id:, name:)
        column = find("board", board_id).add_column(by: agent, name: Input.text("name", name, required: true))
        invalid!(column) unless column.persisted?
        Shapes.column(column)
      end

      def update_column(column_id:, name: nil, position: nil)
        column = find("column", column_id)
        name, position = Input.text("name", name), Input.position("position", position)
        column.rename(by: agent, name: name) || invalid!(column) if name
        column.move_to(position, by: agent) if position
        Shapes.column(column.reload)
      end

      # A column with cards needs another to hand them to.
      def delete_column(column_id:, cards_to_column_id: nil)
        column = find("column", column_id)
        to = Input.id("cards_to_column_id", cards_to_column_id)
        refusing { column.remove(by: agent, cards_to: to && column.board.columns.find(to)) }
        deleted(column)
      end

      def create_label(project_id:, name:, color: nil)
        label = Label.create_for(project: find("project", project_id), by: agent, name: Input.text("name", name, required: true),
          color: Input.choice("color", color, Label::COLORS))
        invalid!(label) unless label.persisted?
        Shapes.label(label)
      end

      def update_label(label_id:, name: nil, color: nil)
        label = find("label", label_id)
        details = { name: Input.text("name", name), color: Input.choice("color", color, Label::COLORS) }.compact
        label.revise(by: agent, **details) || invalid!(label)
        Shapes.label(label)
      end

      def delete_label(label_id:)
        label = find("label", label_id)
        label.remove(by: agent)
        deleted(label)
      end

      # Puts a board or to-do list on the project's hill chart: 0 to 49 is
      # still being figured out, 50 to 100 is being done.
      def move_on_hill(project_id:, type:, id:, position:)
        project = find("project", project_id)
        type = Input.choice("type", type, %w[ board todo_list ]) or raise Invalid, "type is required"
        place = Input.integer("position", position, required: true, min: 0, cap: 100)
        trackable = HillChart.new(project).find_trackable("#{type}-#{Input.id("id", id, required: true)}")
        point = HillChartPoint.place(trackable: trackable, by: agent, position: place)
        invalid!(point) if point.errors.any?
        { type: type, id: trackable.id, name: trackable.name, position: point.position }
      end

      private
        # A refusal the models raise as ArgumentError, in their words.
        def refusing
          yield
        rescue ArgumentError => error
          raise Invalid, error.message
        end

        def deleted(record)
          { type: record.class.name.underscore, id: record.id, deleted: true }
        end
    end
  end
end
