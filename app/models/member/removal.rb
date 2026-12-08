# The owner removes members. A removed member keeps their row, so what they
# wrote stays attributed, but loses every session and cannot sign in again.
module Member::Removal
  extend ActiveSupport::Concern

  def active?
    removed_at.nil?
  end

  def can_remove?(member)
    owner? && active? && member != self && !member.owner? && member.active?
  end

  def remove!(by:)
    raise NotAllowed, "only the owner can remove this member" unless by.can_remove?(self)

    transaction do
      update!(removed_at: Time.current)
      sessions.destroy_all
      calendar_feeds.active.update_all(revoked_at: Time.current)
    end
  end
end
