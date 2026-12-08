# A project's published notes are kept in an order its members choose. A note
# joins the end of the list when it is written, or when its draft is published.
# Positions are whole numbers, renumbered from 0 on every move.
module Note::Ordering
  extend ActiveSupport::Concern

  DIRECTIONS = %w[ up down ].freeze

  included do
    scope :ordered, -> { order(:position, :id) }
    before_save :place_at_end, if: -> { published_at_changed? && published_at_was.nil? }
  end

  # Moves a published note one place up or down. At either end it stays put.
  def move!(direction, by:)
    Access.new(by).change!(self)
    raise ArgumentError, "direction must be up or down" unless DIRECTIONS.include?(direction.to_s)
    raise NotAllowed, "a draft has no place in the list" if draft?

    transaction do
      notes = project.notes.published.ordered.to_a
      from = notes.index(self)
      to = direction.to_s == "up" ? from - 1 : from + 1
      next unless to.between?(0, notes.size - 1)

      notes[from], notes[to] = notes[to], notes[from]
      notes.each_with_index { |note, index| note.update_column(:position, index) unless note.position == index }
    end
    reload
  end

  # Moves a published note to an exact zero-based index in the project's list.
  def move_to!(position, by:)
    Access.new(by).change!(self)
    raise NotAllowed, "a draft has no place in the list" if draft?

    target = Integer(position)
    transaction do
      notes = project.notes.published.ordered.to_a
      notes.delete(self)
      notes.insert(target.clamp(0, notes.size), self)
      notes.each_with_index { |note, index| note.update_column(:position, index) unless note.position == index }
    end
    reload
  end

  private
    def place_at_end
      self.position = (project.notes.published.where.not(id: id).maximum(:position) || -1) + 1
    end
end
