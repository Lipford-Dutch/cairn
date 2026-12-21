# A kanban board in a project: columns of cards. Who may see or change it is
# decided by Access through its project. Every change to a board, its columns,
# cards or steps is announced to people viewing it once it is saved.
class Board < ApplicationRecord
  include Board::Archiving

  DEFAULT_COLUMNS = [ "To do", "Doing", "Done" ].freeze

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  belongs_to :finishing_column_setting, class_name: "Column", foreign_key: :finishing_column_id, optional: true
  has_many :columns, -> { ordered }, dependent: :destroy
  has_many :cards, dependent: :destroy

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 100 }
  validate :finishing_column_on_this_board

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

  def revise(by:, name: :keep, finishing_column_id: :keep)
    check_change!(by)
    attrs = {}
    attrs[:name] = name unless name == :keep
    attrs[:finishing_column_id] = finishing_column_id.presence unless finishing_column_id == :keep
    previous_finishing_id = finishing_column&.id
    saved = transaction do
      update(attrs).tap { |ok| refresh_finishing_search_entries(previous_finishing_id) if ok }
    end
    announce_change if saved
    saved
  end

  def rename(by:, name:)
    revise(by: by, name: name)
  end

  def add_column(by:, name:)
    check_change!(by)
    previous_finishing_id = finishing_column&.id
    transaction do
      columns.create(name: name, position: Column.next_position(board_id: id)).tap do |column|
        refresh_finishing_search_entries(previous_finishing_id) if column.persisted?
      end
    end.tap { |column| announce_change if column.persisted? }
  end

  def refresh_finishing_search_entries(previous_finishing_id)
    current_finishing_id = columns.reset.then { finishing_column&.id }
    return if previous_finishing_id == current_finishing_id

    SearchEntry.refresh_cards_in_columns([ previous_finishing_id, current_finishing_id ])
  end

  def changeable?(access)
    !archived? && access.change?(self)
  end

  def check_change!(by)
    Access.new(by).change!(project)
    raise NotAllowed, "this board is archived" if archived?
  end

  # The columns with their cards, assignees and steps, in a fixed number of
  # queries however many cards there are.
  def columns_for_display
    columns.includes(automation: :auto_assign_agent, active_cards: [ { assignees: :owned_by }, :steps, :labels, :milestone, { vote: :ballots }, :github_links ])
  end

  # The automatic finishing column when none is named on the board: the first
  # column named Done, Complete, Completed or Finished, else the last column.
  def default_finishing_column(loaded_columns = nil)
    list = loaded_columns || columns.to_a
    list.find { |column| Column::TERMINAL_NAMES.include?(column.name.to_s.downcase) } || list.last
  end

  # The one rule for which column means finished on this board: the column
  # named on the board if set, else default_finishing_column.
  def finishing_column(loaded_columns = nil)
    list = loaded_columns || columns.to_a
    if finishing_column_id.present?
      chosen = list.find { |column| column.id == finishing_column_id }
      return chosen if chosen
    end
    default_finishing_column(list)
  end

  # Tells everyone viewing the board to refresh, after the current
  # transaction commits, so what they fetch is already saved.
  def announce_change
    ActiveRecord.after_all_transactions_commit do
      Turbo::StreamsChannel.broadcast_refresh_to(self)
    end
  end

  private
    def finishing_column_on_this_board
      return if finishing_column_id.blank?
      return if columns.exists?(id: finishing_column_id)

      errors.add(:finishing_column_id, "must be a column on this board")
    end
end
