module Cairn
  class AgentApi
    # What is done to cards besides creating, editing and moving them.
    module Cards
      CHANGES = Card::Bulk::OPERATIONS

      def archive_card(card_id:)
        card = find("card", card_id)
        card.archive!(by: agent) unless card.archived?
        Shapes.card(card.reload, access: access)
      end

      def restore_card(card_id:)
        card = find("card", card_id)
        card.restore!(by: agent) if card.archived?
        Shapes.card(card.reload, access: access)
      end

      # Moves the card to a column on any board they may change, or copies it
      # there. Moved to another project, it says how many blocked-by and
      # blocking links it left behind (dropped_dependencies).
      def transfer_card(card_id:, column_id:, mode: nil)
        card, column = find("card", card_id), find("column", column_id)
        mode = Input.choice("mode", mode, Card::Transfer::MODES) || "move"
        transfer = Card::Transfer.new(card: card, column: column, by: agent, mode: mode)
        result = refusing { transfer.call }
        shape = Shapes.card(Card.find(result.id), access: access)
        transfer.dropped_dependencies.positive? ? shape.merge(dropped_dependencies: transfer.dropped_dependencies) : shape
      end

      def label_card(card_id:, label_id:)
        card = find("card", card_id)
        label = card.project.labels.find(Input.id("label_id", label_id, required: true))
        card_label = card.add_label(label, by: agent)
        invalid!(card_label) unless card_label.persisted?
        Shapes.card(card.reload, access: access)
      end

      def unlabel_card(card_id:, label_id:)
        card = find("card", card_id)
        card.remove_label(card.project.labels.find(Input.id("label_id", label_id, required: true)), by: agent)
        Shapes.card(card.reload, access: access)
      end

      # One change to many cards on a board: all of them or none.
      def change_cards(board_id:, card_ids:, change:, column_id: nil, assignee_id: nil, due_on: nil, priority: nil, label_id: nil, milestone_id: nil)
        board = find("board", board_id)
        change = Input.choice("change", change, CHANGES) or raise Invalid, "change is required"
        ids = Input.ids("card_ids", card_ids).uniq
        cards = board.cards.not_trashed.where(id: ids).to_a
        raise ActiveRecord::RecordNotFound if cards.size != ids.size

        column = board.columns.find(Input.id("column_id", column_id, required: true)) if change == "move"
        assignee = Input.id("assignee_id", assignee_id, required: %w[ assign unassign ].include?(change))
        due_on = Input.date("due_on", due_on)
        priority = Input.choice("priority", priority, Card::Priority::NAMES) if change == "priority"
        label = Input.id("label_id", label_id, required: change == "label")
        milestone = Input.id("milestone_id", milestone_id) if change == "milestone"
        count = refusing do
          Card::Bulk.new(cards: cards, by: agent)
            .apply(change, column: column, assignee_id: assignee, due_on: due_on, priority: priority, label_id: label, milestone_id: milestone)
        end
        { changed: count, card_ids: cards.map(&:id) }
      end

      def delete_step(step_id:)
        step = find("step", step_id)
        step.remove(by: agent)
        deleted(step)
      end

      def link_github(card_id:, url:)
        link = GithubLink.add(card: find("card", card_id), url: Input.text("url", url, required: true), by: agent)
        invalid!(link) unless link.persisted?
        Shapes.github_link(link)
      end

      def unlink_github(github_link_id:)
        link = find("github_link", github_link_id)
        link.remove(by: agent)
        deleted(link)
      end
    end
  end
end
