# "Blocked by" and its mirror "Blocking": cards in one project waiting on each
# other (CardDependency). A card is blocked while any card it waits on is
# unfinished; a blocker is finished when it sits in its board's finishing
# column (Board#finishing_column), is archived or is in the trash. Optional:
# a card with none shows nothing.
module Card::Dependencies
  extend ActiveSupport::Concern

  # How many cards the picker offers for one search.
  PICK_LIMIT = 8

  included do
    has_many :blocker_links, class_name: "CardDependency", inverse_of: :card, dependent: :delete_all
    has_many :blockers, through: :blocker_links
    has_many :blocking_links, class_name: "CardDependency", foreign_key: :blocker_id, inverse_of: :blocker, dependent: :delete_all
    has_many :blocking_events, class_name: "Event", foreign_key: :blocker_id, inverse_of: :blocker, dependent: :delete_all
    has_many :blocked_cards, through: :blocking_links, source: :card
  end

  class_methods do
    # The ids among these cards that wait on an unfinished card, in a fixed
    # number of queries however many there are.
    def blocked_ids(card_ids)
      pairs = CardDependency.where(card_id: card_ids).pluck(:card_id, :blocker_id)
      return Set.new if pairs.empty?

      finished = finished_ids(pairs.map(&:last).uniq)
      pairs.reject { |_card_id, blocker_id| finished.include?(blocker_id) }.to_set(&:first)
    end

    # The ids among these that count as finished for what they block.
    def finished_ids(card_ids)
      cards = where(id: card_ids).select(:id, :board_id, :column_id, :archived_at, :trashed_at).to_a
      boards = Board.where(id: cards.map(&:board_id).uniq).includes(:columns).index_by(&:id)
      finishing = boards.transform_values { |board| board.finishing_column(board.columns.to_a)&.id }
      cards.select { |card| card.archived_at || card.trashed_at || finishing[card.board_id] == card.column_id }.to_set(&:id)
    end
  end

  def blocked?
    self.class.blocked_ids([ id ]).include?(id)
  end

  # What it waits on and what waits on it, leaving out cards in the trash,
  # with whether each is finished: [[card, finished], ...] by title. seen_by,
  # an Access, leaves out those the reader may not see: a client is shown
  # only the cards shown to clients.
  def blockers_with_state(seen_by: nil)
    with_state(blockers, seen_by)
  end

  def blocking_with_state(seen_by: nil)
    with_state(blocked_cards, seen_by)
  end

  # Cards in the project it could wait on, matching a search on the title:
  # not itself, not one it already waits on, and not one waiting on it.
  def blocker_candidates(query)
    query = query.to_s.squish
    return Card.none if query.blank?

    Card.in_project(project).active.where.not(id: [ id, *blocker_ids, *waiting_ids ])
      .where("cards.title LIKE ? ESCAPE '\\'", "%#{Card.sanitize_sql_like(query)}%")
      .includes(:board, :column).order(updated_at: :desc).limit(PICK_LIMIT)
  end

  # Marks this card as waiting on blocker. Returns the CardDependency, with
  # errors when it may not be (itself, another project, a loop).
  def add_blocker(blocker, by:)
    Access.new(by).change!(self)
    link = blocker_links.find_or_initialize_by(blocker: blocker)
    return link if link.persisted?

    announce_dependency_change(blocker) if link.save
    link
  end

  def remove_blocker(blocker, by:)
    removed = transaction do
      Access.new(by).change!(self)
      blocker_links.where(blocker: blocker).delete_all.positive?
    end
    announce_dependency_change(blocker) if removed
    removed
  end

  # Tells boards showing a card this one blocks that it may have finished or
  # come back, when they are not this card's own board.
  def announce_blocked_boards
    Board.where(id: blocked_cards.select(:board_id)).where.not(id: board_id).find_each(&:announce_change)
  end

  # Drops every link to and from the card, as it leaves for another project
  # (Card::Transfer). Returns how many there were.
  def drop_dependencies
    boards = Board.where(id: blockers.select(:board_id)).or(Board.where(id: blocked_cards.select(:board_id))).to_a
    dropped = blocker_links.delete_all + blocking_links.delete_all
    boards.each(&:announce_change)
    dropped
  end

  private
    # Every card that waits on this one, directly or through others.
    def waiting_ids
      seen = Set.new
      frontier = [ id ]
      while frontier.any?
        frontier = CardDependency.where(blocker_id: frontier).pluck(:card_id).uniq - seen.to_a
        seen.merge(frontier)
      end
      seen.to_a
    end

    def with_state(scope, access)
      cards = scope.not_trashed.includes(:column, board: :project).sort_by { |card| [ card.title.downcase, card.id ] }
      cards = cards.select { |card| access.see?(card) } if access
      finished = self.class.finished_ids(cards.map(&:id))
      cards.map { |card| [ card, finished.include?(card.id) ] }
    end

    # The whole set at once, as the API gives it: blocked_by_ids. Inside the
    # caller's transaction; adds errors and returns false when any is refused.
    def replace_blockers(ids)
      unless ids.all? { |id| id.is_a?(Integer) || id.to_s.match?(/\A\d+\z/) }
        errors.add(:base, "Blocked by must be given as card ids")
        return false
      end
      ids = ids.map(&:to_i).uniq
      wanted = Card.in_project(project).not_trashed.where(id: ids).to_a
      if wanted.size != ids.size
        errors.add(:base, "Blocked by must be cards in this project")
        return false
      end

      blocker_links.where.not(blocker_id: ids).delete_all
      (ids - blocker_links.pluck(:blocker_id)).each do |blocker_id|
        link = blocker_links.create(blocker: wanted.find { |card| card.id == blocker_id })
        next if link.persisted?

        link.errors.full_messages.each { |message| errors.add(:base, message) }
        return false
      end
      true
    end

    def announce_dependency_change(blocker)
      board.announce_change
      blocker.board.announce_change unless blocker.board_id == board_id
    end
end
