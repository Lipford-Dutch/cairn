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

  def member_avatar(member, size: :feed)
    tag.span member_initials(member), class: [ "avatar", "avatar--#{size}", ("avatar--agent" if member.agent?) ],
      title: member_label(member), aria: { hidden: true }
  end

  def member_chip(member)
    tag.span member_label(member), class: [ "chip", (member.agent? ? "chip--agent" : "chip--person") ]
  end

  # The names of several members, each as a chip.
  def member_chips(members)
    safe_join(members.map { |member| member_chip(member) }, " ")
  end
end
