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
  # A member with a picture shows it instead, served by AvatarsController
  # from Cairn itself; its URL changes with the picture. size: :lg is the
  # profile page's preview.
  def member_avatar(member, small: false, size: nil)
    size_class = case size&.to_sym
    when :xs then "avatar--xs"
    when :sm, :small then "avatar--small"
    when :lg, :large then "avatar--large"
    else ("avatar--small" if small)
    end
    picture = member.avatar? ? member.avatar.blob : nil
    tag.span class: [ "avatar", size_class, ("avatar--agent" if member.agent?), ("avatar--image" if picture) ],
      title: member_label(member), aria: { hidden: true }, data: { initials: member_initials(member) } do
      image_tag(member_avatar_path(member, v: picture.id), alt: "", class: "avatar__image", loading: "lazy", decoding: "async") if picture
    end
  end

  def member_chip(member)
    if member.agent?
      tag.span member_label(member), class: [ "chip", "chip--agent" ]
    else
      tag.span class: "assignee-inline" do
        safe_join([
          member_avatar(member, size: :xs),
          tag.span(member_label(member), class: "assignee-inline__name")
        ])
      end
    end
  end

  # The names of several members, each rendered with member_chip.
  def member_chips(members)
    safe_join(members.map { |member| member_chip(member) }, " ")
  end

  # A card's priority as plain metadata with a small flag: urgent in the danger
  # color, high in the waiting color, normal and low muted. Nothing when unset.
  # quiet: true also leaves out normal, for the board where it is the usual case.
  def priority_meta(record, quiet: false)
    priority = record.try(:priority)
    return if priority.blank? || (quiet && priority == "normal")

    label = priority.capitalize
    tag.span class: [ "priority-meta", "priority-meta--#{priority}" ], title: "#{label} priority" do
      safe_join([ icon("flag"), label ])
    end
  end

  # "Due 2026-12-04" as plain tabular-nums metadata, switching color when overdue or due soon.
  def due_chip(due_on)
    return unless due_on

    today = Date.current
    state_class = if due_on < today
      "due-meta--overdue"
    elsif due_on == today
      "due-meta--today"
    elsif due_on <= today + 2
      "due-meta--soon"
    end
    tag.span class: [ "due-meta", state_class ] do
      safe_join([ icon("calendar"), "Due #{l(due_on, format: :cairn)}" ])
    end
  end

  # A work request's state, tinted in its semantic color: Queued, Started, Finished, Failed, Cancelled.
  def work_chip(request)
    tag.span request.status.capitalize, class: [ "chip", "work-status", "work-status--#{request.status}" ]
  end
end
