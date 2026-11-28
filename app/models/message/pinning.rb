# A pinned message stays at the top of the board for everyone on the project.
# Only a published message can be pinned.
module Message::Pinning
  extend ActiveSupport::Concern

  included do
    scope :pinned, -> { where.not(pinned_at: nil) }
    scope :unpinned, -> { where(pinned_at: nil) }
  end

  def pinned?
    pinned_at.present?
  end

  def pin!(by:)
    Access.new(by).change!(self)
    raise NotAllowed, "a draft cannot be pinned" if draft?

    update!(pinned_at: Time.current) unless pinned?
  end

  def unpin!(by:)
    Access.new(by).change!(self)
    update!(pinned_at: nil)
  end
end
