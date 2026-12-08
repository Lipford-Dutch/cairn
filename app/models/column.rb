# A column on a board. Its cards keep their order in it; see Positioned.
class Column < ApplicationRecord
  include Positioned, Column::Removal

  belongs_to :board
  has_many :cards
  has_many :active_cards, -> { active.ordered }, class_name: "Card"
  has_one :automation, class_name: "ColumnAutomation", dependent: :destroy

  delegate :project, to: :board

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 60 }

  scope :in_project, ->(project) { joins(:board).where(boards: { project_id: project.id }) }

  TERMINAL_NAMES = %w[ done complete completed finished ].freeze

  # Where finished work goes: the board's last column, or one named Done or
  # Complete. A repeating card moved here starts its next one.
  def terminal?
    TERMINAL_NAMES.include?(name.to_s.downcase) || board.columns.last == self
  end

  def rename(by:, name:)
    Access.new(by).change!(self)
    update(name: name).tap { |saved| board.announce_change if saved }
  end

  # Moves the column to this place on its board (0 is first).
  def move_to(position, by:)
    Access.new(by).change!(self)
    transaction do
      ids = Column.where(board_id: board_id).where.not(id: id).ordered.ids
      ids.insert(position.to_i.clamp(0, ids.size), id)
      Column.write_order(ids, board_id: board_id)
    end
    board.announce_change
  end

  # Adds a card at the bottom of the column. Returns it, unsaved with errors
  # when invalid.
  def add_card(by:, title:)
    Access.new(by).change!(self)
    transaction do
      cards.create(board: board, created_by: by, title: title, position: Card.next_position(column_id: id))
    end.tap { |card| board.announce_change if card.persisted? }
  end
end
