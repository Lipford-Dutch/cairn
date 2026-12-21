# Batch-loaded indicators for card tiles on a board (description present,
# attachment count, comment count, latest active/failed agent work, and
# whether it waits on an unfinished card) in a
# fixed number of queries without bloating Board#columns_for_display.
class Board::CardIndicators
  def self.for(columns)
    card_ids = columns.flat_map { |col| col.active_cards.map(&:id) }
    return new({}, {}, {}, Set.new) if card_ids.empty?

    rich_texts = ActionText::RichText
      .where(record_type: "Card", record_id: card_ids, name: "description")
      .where.not(body: [ nil, "" ])
      .index_by(&:record_id)
    comment_counts = Comment.where(commentable_type: "Card", commentable_id: card_ids).group(:commentable_id).count
    active_work = WorkRequest.where(item_type: "Card", item_id: card_ids, status: %w[ queued started failed ]).order(:id).index_by(&:item_id)

    new(rich_texts, comment_counts, active_work, Card.blocked_ids(card_ids))
  end

  def initialize(rich_texts, comment_counts, active_work, blocked_ids)
    @rich_texts = rich_texts
    @comment_counts = comment_counts
    @active_work = active_work
    @blocked_ids = blocked_ids
  end

  def blocked?(card)
    @blocked_ids.include?(card.id)
  end

  def description?(card)
    @rich_texts.key?(card.id)
  end

  def attachments_count(card)
    rich_text = @rich_texts[card.id]
    return 0 unless rich_text

    rich_text.body.attachments.count { |attachment| attachment.attachable.is_a?(ActiveStorage::Blob) }
  end

  def comments_count(card)
    @comment_counts[card.id].to_i
  end

  def active_work(card)
    @active_work[card.id]
  end
end
