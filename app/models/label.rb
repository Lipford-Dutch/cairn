# A project-scoped card label from Cairn's curated muted palette.
class Label < ApplicationRecord
  COLORS = %w[ stone pine cobalt amber coral plum ].freeze

  belongs_to :project
  has_many :card_labels, dependent: :destroy
  has_many :cards, through: :card_labels

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 40 },
    uniqueness: { scope: :project_id, case_sensitive: false }
  validates :color, inclusion: { in: COLORS }

  scope :by_name, -> { order(Arel.sql("lower(labels.name)"), :id) }

  def self.create_for(project:, by:, name:, color: "stone")
    Access.new(by).change!(project)
    project.labels.create(name: name, color: color.presence || "stone")
  end

  def revise(by:, **attributes)
    Access.new(by).change!(self)
    update(attributes.slice(:name, :color))
  end

  def remove(by:)
    Access.new(by).change!(self)
    destroy!
  end
end
