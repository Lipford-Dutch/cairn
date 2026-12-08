# A kanban board in a project: columns of cards. Who may see or change it is
# decided by Access through its project. Every change to a board, its columns,
# cards or steps is announced to people viewing it once it is saved.
class Board < ApplicationRecord
  DEFAULT_COLUMNS = [ "To do", "Doing", "Done" ].freeze

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :columns, -> { ordered }, dependent: :destroy
  has_many :cards, dependent: :destroy

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 100 }

  scope :by_name, -> { order(Arel.sql("lower(boards.name)"), :id) }

  # Starts a board with three columns. Returns it, unsaved with errors when
  # the name is invalid.
  def self.start(project:, by:, name:)
    Access.new(by).change!(project)

    board = new(project: project, created_by: by, name: name)
    transaction do
      DEFAULT_COLUMNS.each_with_index { |column, index| board.columns.build(name: column, position: index) }
      board.save
    end
    board
  end

  def rename(by:, name:)
    Access.new(by).change!(self)
    update(name: name).tap { |saved| announce_change if saved }
  end

  def add_column(by:, name:)
    Access.new(by).change!(self)
    transaction do
      columns.create(name: name, position: Column.next_position(board_id: id))
    end.tap { |column| announce_change if column.persisted? }
  end

  # The columns with their cards, assignees and steps, in a fixed number of
  # queries however many cards there are.
  def columns_for_display
    columns.includes(automation: :auto_assign_agent, active_cards: [ { assignees: :owned_by }, :steps, :labels, { vote: :ballots }, :github_links ])
  end

  # Tells everyone viewing the board to refresh, after the current
  # transaction commits, so what they fetch is already saved.
  # Where finished work goes (v0.4, a merged pull request): the first column
  # named Done, Complete or the like, otherwise the last one.
  def finishing_column
    list = columns.to_a
    list.find { |column| Column::TERMINAL_NAMES.include?(column.name.to_s.downcase) } || list.last
  end

  def announce_change
    ActiveRecord.after_all_transactions_commit do
      Turbo::StreamsChannel.broadcast_refresh_to(self)
    end
  end
end
