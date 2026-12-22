# A person's account: changing the email address they sign in with, and the
# install's owner handing ownership to someone else. One owner at a time.
module Member::Account
  extend ActiveSupport::Concern

  included do
    # A reset link is for one address: changing the email, like changing the
    # password, makes every link already sent unusable.
    generates_token_for :password_reset, expires_in: 15.minutes do
      [ password_salt&.last(10), email_address ]
    end
  end

  # A person changes their own address with their current password; the
  # owner changes anyone's without one. Every other session is signed out
  # (all of them when the owner made the change; keep is the one to stay).
  # Returns false with errors when it is refused or the address is not valid.
  def change_email(to:, by:, current_password: nil, keep: nil)
    raise NotAllowed, "only the owner can change someone else's email" unless can_change_email?(by)

    if by == self && !authenticate(current_password.to_s)
      errors.add(:current_password, "is not right")
      return false
    end

    changed = update(email_address: to.to_s)
    sessions.where.not(id: (keep&.id if by == self)).destroy_all if changed
    changed
  end

  def can_change_email?(by)
    person? && active? && by.person? && by.active? && !by.read_only? && (by == self || by.owner?)
  end

  # Who the owner may hand ownership to: another active person on no
  # client-only account (a client becomes team first, on a project).
  def can_take_ownership?
    person? && active? && !owner? && !client_account?
  end

  # The owner makes to the owner, after typing their password. They stay a
  # member, on every project as a team member, so they lose sight of nothing.
  def hand_over_ownership!(to:, password:)
    raise NotAllowed, "only the owner can hand over ownership" unless owner? && active? && !read_only?
    raise NotAllowed, "that is not your current password" unless authenticate(password.to_s)

    self.class.hand_over_ownership!(from: self, to: to)
  end

  class_methods do
    # The move itself, for the web (after the password) and for
    # `bin/cairn user owner` on the server.
    # Both people are locked and checked again inside the transaction, and a
    # unique index on owner refuses a second owner, so two handovers at once
    # leave one owner.
    def hand_over_ownership!(from:, to:)
      raise NotAllowed, "#{to.name} cannot be the owner" unless to.can_take_ownership?

      transaction do
        from.lock!
        to.lock!
        raise NotAllowed, "#{from.name} is no longer the owner" unless from.owner? && from.active?
        raise NotAllowed, "#{to.name} cannot be the owner" unless to.can_take_ownership?

        Project.find_each do |project|
          membership = Membership.find_or_initialize_by(project: project, member: from)
          membership.update!(role: "member")
        end
        from.update!(owner: false)
        to.update!(owner: true)
        # What a connected app does is done in the owner's name.
        Link::Connection.where(created_by: from).update_all(created_by_id: to.id)
        Link::PairingCode.usable.where(created_by: from).update_all(voided_at: Time.current, updated_at: Time.current)
      end
    end
  end
end
