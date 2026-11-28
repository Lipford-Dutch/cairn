# A member @mentioned in formatted text: a comment, or a card's description, a
# to-do's notes, a message or a note. Kept in line with the text on every
# save (FormattedText#record_mentions), only for members who could see the
# source then. Assignments and activity (M7) and notifications (M10) read
# these; ask Access whether the member can still see the source before
# showing or sending anything.
class Mention < ApplicationRecord
  include Notifiable

  belongs_to :source, polymorphic: true
  belongs_to :project
  belongs_to :member
  belongs_to :mentioned_by, class_name: "Member", optional: true

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
end
