# The owner removes members. A removed member keeps their row, so what they
# wrote stays attributed, but loses every session, calendar feed and share
# link and cannot sign in again until the owner restores them.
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
      ShareLink.where(created_by: self, revoked_at: nil).update_all(revoked_at: Time.current)
    end
  end

  # Only a removed person comes back; a removed agent is made again instead.
  def can_restore?(member)
    owner? && active? && !read_only? && member.person? && !member.active?
  end

  # Lets a removed person sign in again with their old password, on the
  # projects they were on. What removal revoked stays revoked.
  def restore!(by:)
    raise NotAllowed, "only the owner can restore this member" unless by.can_restore?(self)

    update!(removed_at: nil)
  end
end
