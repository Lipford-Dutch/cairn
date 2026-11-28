module FormattedTextHelper
  # The editor for formatted text in a project. Files come in by the attach
  # button, drag and drop or paste (Trix uploads them through
  # UploadsController); typing @ offers the project's members to mention.
  def formatted_text_field(form, attribute, project:, **options)
    members = project.mentionable_members.map do |member|
      { name: member.name, sgid: member.attachable_sgid, content: render("members/mention", member: member) }
    end
    tag.div class: "formatted-text", data: { controller: "formatted-text",
      formatted_text_members_value: members.to_json, formatted_text_limit_value: Upload.limit } do
      safe_join([
        form.rich_textarea(attribute, **options),
        tag.ul(class: "mention-list", role: "listbox", hidden: true, aria: { label: "People to mention" },
          data: { formatted_text_target: "list" }),
        tag.p(class: "field-note", role: "alert", hidden: true, data: { formatted_text_target: "note" })
      ])
    end
  end

  # Whether a mentioned member is on the project being shown. The ids are
  # loaded once per request, however many mentions a page renders.
  def mention_on_project?(member)
    return false unless @project

    Current.mentionable_ids ||= {}
    ids = Current.mentionable_ids[@project.id] ||= @project.mentionable_members.ids.to_set
    ids.include?(member.id)
  end
end
