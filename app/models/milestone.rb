# An optional target in a project: a name, an optional date, and how much of
# its work (cards and to-do lists) is finished. Off until the first one is made.
# Cards count as finished by the board's one finishing-column rule; to-do lists
# contribute their completed vs total non-trashed to-dos.
class Milestone < ApplicationRecord
  include DueDate

  Progress = Data.define(:done, :total, :cards_done, :cards_total, :todos_done, :todos_total) do
    def percent
      total.positive? ? (done * 100.0 / total).round : 0
    end

    def empty?
      total.zero?
    end

    def complete?
      total.positive? && done == total
    end
  end

  EMPTY_PROGRESS = Progress.new(done: 0, total: 0, cards_done: 0, cards_total: 0, todos_done: 0, todos_total: 0).freeze

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :cards, dependent: :nullify
  has_many :todo_lists, dependent: :nullify

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 100 }

  # Dated milestones first (earliest first), then undated ones by name.
  scope :ordered, -> {
    order(Arel.sql("CASE WHEN milestones.due_on IS NULL THEN 1 ELSE 0 END"), :due_on, Arel.sql("lower(milestones.name)"), :id)
  }

  def self.start(project:, by:, name:, due_on: nil)
    Access.new(by).change!(project)
    create(project: project, created_by: by, name: name, due_on: due_on)
  end

  # Computes progress for a collection of milestones in a fixed number of queries.
  def self.progress_for(milestones)
    list = Array(milestones)
    return {} if list.empty?

    ids = list.map(&:id)
    counts = ids.index_with { { cards_done: 0, cards_total: 0, todos_done: 0, todos_total: 0 } }

    active_cards = Card.active.joins(:board)
      .where(milestone_id: ids, boards: { archived_at: nil })
      .select(:id, :milestone_id, :board_id, :column_id)
      .to_a

    if active_cards.any?
      board_ids = active_cards.map(&:board_id).uniq
      boards = Board.where(id: board_ids).includes(:columns).index_by(&:id)
      finishing_ids = boards.transform_values do |board|
        cols = board.columns.to_a
        cols.size > 1 ? board.finishing_column(cols)&.id : nil
      end

      active_cards.each do |card|
        bucket = counts[card.milestone_id]
        bucket[:cards_total] += 1
        bucket[:cards_done] += 1 if finishing_ids[card.board_id] && card.column_id == finishing_ids[card.board_id]
      end
    end

    active_lists = TodoList.active.where(milestone_id: ids).pluck(:id, :milestone_id)
    if active_lists.any?
      list_to_milestone = active_lists.to_h
      Todo.not_trashed.where(todo_list_id: list_to_milestone.keys)
        .pluck(:todo_list_id, :completed_at)
        .each do |list_id, completed_at|
          bucket = counts[list_to_milestone[list_id]]
          bucket[:todos_total] += 1
          bucket[:todos_done] += 1 if completed_at.present?
        end
    end

    counts.transform_values do |bucket|
      Progress.new(
        done: bucket[:cards_done] + bucket[:todos_done],
        total: bucket[:cards_total] + bucket[:todos_total],
        cards_done: bucket[:cards_done],
        cards_total: bucket[:cards_total],
        todos_done: bucket[:todos_done],
        todos_total: bucket[:todos_total]
      )
    end
  end

  def revise(by:, **attributes)
    Access.new(by).change!(self)
    update(attributes.slice(:name, :due_on))
  end

  def remove(by:)
    Access.new(by).change!(self)
    destroy!
  end

  def progress
    self.class.progress_for([ self ])[id] || EMPTY_PROGRESS
  end

  def overdue?
    due_on.present? && due_on < Date.current && !progress.complete?
  end
end
