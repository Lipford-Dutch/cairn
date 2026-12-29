# A published note (a doc) has a place in its Docs & Files folder, among the
# folder's docs, files and links (Vault). It joins the end of its folder when
# it is written, or when its draft is published. Moving it renumbers that one
# folder from 0, the same order the Docs & Files page saves; there is no
# second, project-wide list of notes to disagree with it.
module Note::Ordering
  extend ActiveSupport::Concern

  DIRECTIONS = %w[ up down ].freeze

  included do
    scope :ordered, -> { order(:position, :id) }
    before_save :place_at_end, if: -> { published_at_changed? && published_at_was.nil? }
  end

  # Moves a published note one place up or down in its folder. At either end
  # it stays put.
  def move!(direction, by:)
    raise ArgumentError, "direction must be up or down" unless DIRECTIONS.include?(direction.to_s)

    reorder_in_folder!(by) do |items|
      from = items.index(self)
      to = direction.to_s == "up" ? from - 1 : from + 1
      items[from], items[to] = items[to], items[from] if to.between?(0, items.size - 1)
      items
    end
  end

  # Moves a published note to an exact zero-based index in its folder.
  def move_to!(position, by:)
    target = Integer(position)
    reorder_in_folder!(by) do |items|
      items.delete(self)
      items.insert(target.clamp(0, items.size), self)
    end
  end

  private
    def place_at_end
      self.position = Vault.next_position(project, folder)
    end

    def reorder_in_folder!(by)
      raise NotAllowed, "a draft has no place in the list" if draft?

      transaction do
        Access.new(by).change!(self)
        items = Vault.new(project, by, folder: folder).items.reject { |item| item.try(:draft?) }
        items = yield(items.map { |item| item == self ? self : item })
        items.each_with_index { |item, index| item.update_column(:position, index) unless item.position == index }
      end
      reload
    end
end
