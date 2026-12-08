# Something a team member can share read-only with anyone holding a link
# (v0.4): a card, a note or a message. See ShareLink.
module Shareable
  extend ActiveSupport::Concern

  included do
    has_many :share_links, as: :shareable, dependent: :destroy
  end
end
