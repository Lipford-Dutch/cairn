# Cards and messages can host a partnership Vote.
module Votable
  extend ActiveSupport::Concern

  included do
    has_one :vote, as: :votable, dependent: :destroy
  end

  def start_vote(by:, quorum: nil)
    Vote.open_for(self, by: by, quorum: quorum)
  end
end
