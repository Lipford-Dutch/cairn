# Soft-delete support for project items (cards, to-dos, messages, notes,
# files and links). Trashed items leave normal listings, boards, Docs & Files
# and FTS5 search, stay recoverable in the project's Trash Bin for 30 days,
# and are hard-deleted after that by PurgeTrashJob.
module Trashable
  extend ActiveSupport::Concern

  RETENTION = 30.days

  included do
    include TrashGuarded
    # Putting it in the trash and taking it out are the writes it still takes.
    before_update -> { refuse_in_trash(self) }, prepend: true, unless: :trashed_at_changed?

    belongs_to :trashed_by, class_name: "Member", optional: true

    scope :not_trashed, -> { where(trashed_at: nil) }
    scope :trashed, -> { where.not(trashed_at: nil) }
    scope :expired_trash, -> { trashed.where(trashed_at: ..RETENTION.ago) }
  end

  def trashed?
    trashed_at.present?
  end

  def trash!(by:)
    check_trash_access!(by)
    changed = transaction do
      reload
      next false if trashed?

      attrs = { trashed_at: Time.current, trashed_by: by }
      attrs[:position] = nil if respond_to?(:position) && (is_a?(Card) || is_a?(Todo))
      update!(attrs)
      repack_order_after_trash!
      remove_from_search_index!
      recheck_work_requests_for_trash!
      record_trash_event(:trashed, by)
      true
    end
    announce_trash_change if changed
    changed
  end

  def restore_from_trash!(by:)
    check_trash_access!(by)
    changed = transaction do
      reload
      next false unless trashed?

      attrs = { trashed_at: nil, trashed_by: nil }
      if is_a?(Card) && !archived?
        attrs[:position] = Card.next_position(column_id: column_id)
      elsif is_a?(Todo) && !completed?
        attrs[:position] = Todo.next_position(todo_list_id: todo_list_id)
      end
      update!(attrs)
      refresh_in_search_index!
      record_trash_event(:recovered, by)
      true
    end
    announce_trash_change if changed
    changed
  end

  def purge!(by:)
    check_trash_access!(by)
    destroyed = destroy!
    announce_trash_change
    destroyed
  end

  private
    # A draft's trashing is its author's alone to know.
    def record_trash_event(action, by)
      Event.record(action, item: self, by: by) unless try(:draft?)
    end

    def check_trash_access!(by)
      if is_a?(Todo)
        todo_list.check_change!(by)
      elsif is_a?(Card)
        board.check_change!(by)
      else
        Access.new(by).change_trashed!(self)
      end
    end

    def repack_order_after_trash!
      if is_a?(Card)
        Card.write_order(Card.active.where(column_id: column_id).ordered.ids, column_id: column_id)
      elsif is_a?(Todo)
        Todo.write_order(Todo.open.where(todo_list_id: todo_list_id).ordered.ids, todo_list_id: todo_list_id)
      end
    end

    def remove_from_search_index!
      SearchEntry.remove(self)
      steps.find_each { |step| SearchEntry.remove(step) } if respond_to?(:steps)
      comments.find_each { |comment| SearchEntry.remove(comment) } if respond_to?(:comments)
    end

    def refresh_in_search_index!
      SearchEntry.refresh(self)
      steps.find_each { |step| SearchEntry.refresh(step) } if respond_to?(:steps)
      comments.find_each { |comment| SearchEntry.refresh(comment) } if respond_to?(:comments)
    end

    def recheck_work_requests_for_trash!
      work_requests.unfinished.find_each(&:recheck!) if respond_to?(:work_requests)
    end

    def announce_trash_change
      if is_a?(Card)
        board.announce_change
        announce_blocked_boards
      elsif is_a?(Todo)
        announce_change
      end
    end
end
