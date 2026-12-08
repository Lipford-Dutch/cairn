# One item's text pointing at another in the same project, by a [[Title]]
# reference or a link to its page. Kept in step by Backlinkable, so an item
# can show what refers to it ("Referenced by").
class ItemLink < ApplicationRecord
  TYPES = %w[ Card Note Message Todo ].freeze

  belongs_to :project
  belongs_to :source, polymorphic: true
  belongs_to :target, polymorphic: true

  validates :source_type, :target_type, inclusion: { in: TYPES }
end
