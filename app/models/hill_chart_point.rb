# Where a to-do list or a board sits on its project's hill chart: 0 to 49 is
# figuring it out (uphill), 50 to 100 is making it happen (downhill). Each
# move keeps the position it left as a snapshot, so the chart can show where
# the work was last time beside where it is now.
class HillChartPoint < ApplicationRecord
  TRACKABLE_TYPES = %w[ TodoList Board ].freeze
  COLORS = Label::COLORS
  UPHILL_END = 49

  belongs_to :project
  belongs_to :trackable, polymorphic: true
  belongs_to :updated_by, class_name: "Member", optional: true
  has_many :snapshots, -> { order(created_at: :desc, id: :desc) }, class_name: "HillChartSnapshot", dependent: :delete_all

  validates :trackable_type, inclusion: { in: TRACKABLE_TYPES }
  validates :position, numericality: { only_integer: true, in: 0..100 }
  validates :color, inclusion: { in: COLORS }
  validate :trackable_in_project

  # Places a list or board on the hill. Returns the point, unsaved with
  # errors when the position or color is invalid.
  def self.place(trackable:, by:, position:, color: nil)
    Access.new(by).change!(trackable)
    point = find_or_initialize_by(trackable: trackable) { |new_point| new_point.project = trackable.project }
    point.move(position: position, color: color, by: by)
    point
  end

  def move(position:, by:, color: nil)
    previous = position_in_database if persisted?
    self.position = position.to_i.clamp(0, 100) if position.present?
    self.color = color if color.present?
    self.updated_by = by
    transaction do
      saved = save
      snapshots.create!(position: previous, recorded_by: by) if saved && !previous.nil? && previous != self.position
      Link::Outbox.hill_moved(self, from: previous, by: by) if saved && previous != self.position
      saved
    end
  end

  def uphill?
    position <= UPHILL_END
  end

  # Where it was before the last move, or nil when it has not moved yet.
  def previous_position
    snapshots.first&.position
  end

  private
    def trackable_in_project
      errors.add(:trackable, "must be in the project") if trackable && project_id && trackable.project_id != project_id
    end
end
