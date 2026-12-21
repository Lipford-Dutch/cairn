# A person's account: changing the email address they sign in with, and the
# install's owner handing ownership to someone else. One owner at a time.
module Member::Account
  extend ActiveSupport::Concern

  # A person changes their own address with their current password; the
  # owner changes anyone's without one. Returns false with errors when it is
  # refused or the address is not valid.
  def change_email(to:, by:, current_password: nil)
    raise NotAllowed, "only the owner can change someone else's email" unless can_change_email?(by)

    if by == self && !authenticate(current_password.to_s)
      errors.add(:current_password, "is not right")
      return false
    end

    update(email_address: to.to_s)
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
    def hand_over_ownership!(from:, to:)
      raise NotAllowed, "#{to.name} cannot be the owner" unless to.can_take_ownership?

      transaction do
        Project.find_each do |project|
          membership = Membership.find_or_initialize_by(project: project, member: from)
          membership.update!(role: "member")
        end
        from.update!(owner: false)
        to.update!(owner: true)
      end
    end
  end
end
