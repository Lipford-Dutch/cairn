# A position a hill chart point held before it was moved.
class HillChartSnapshot < ApplicationRecord
  belongs_to :hill_chart_point
  belongs_to :recorded_by, class_name: "Member", optional: true

  validates :position, numericality: { only_integer: true, in: 0..100 }
end
