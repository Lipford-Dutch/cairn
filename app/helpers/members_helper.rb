# How a member is shown as a name, chip or avatar (docs/DESIGN.md section 8).
# An agent always reads "Claude · Keith", its name then its owner's, on the
# agent tint, so people and agents look alike but never get mixed up.
module MembersHelper
  def member_label(member)
    member.agent? && member.owned_by ? "#{member.name} · #{member.owned_by.name}" : member.name
  end

  # Up to two initials from the name: "Pat Person" is PP, "Claude" is C.
  def member_initials(member)
    member.name.to_s.split.first(2).map { |word| word[0] }.join.upcase.presence || "?"
  end

  # The initials are drawn by CSS from data-initials, so they stay out of the
  # text of the row: the name beside the avatar is what is read and copied.
  def member_avatar(member, small: false)
    tag.span class: [ "avatar", ("avatar--small" if small), ("avatar--agent" if member.agent?) ],
      title: member_label(member), aria: { hidden: true }, data: { initials: member_initials(member) }
  end

  def member_chip(member)
    tag.span member_label(member), class: [ "chip", (member.agent? ? "chip--agent" : "chip--person") ]
  end

  # The names of several members, each as a chip.
  def member_chips(members)
    safe_join(members.map { |member| member_chip(member) }, " ")
  end

  # "Due 2026-12-04" on the quiet chip, in the danger color once it is past.
  def due_chip(due_on)
    return unless due_on

    overdue = due_on < Date.current
    tag.span "Due #{l(due_on, format: :cairn)}", class: [ "chip", "chip--due", ("chip--overdue" if overdue) ]
  end

  # A work request's state, outlined in its color: Queued, Started, Finished, Failed, Cancelled.
  def work_chip(request)
    tag.span request.status.capitalize, class: [ "chip", "work-status", "work-status--#{request.status}" ]
  end
end
