module FormattedTextHelper
  MENTION_TYPE = "application/vnd.cairn.mention".freeze

  # The editor for formatted text in a project (Lexxy). Files come in by the
  # attach button, drag and drop or paste and upload through
  # UploadsController; typing @ offers the project's members to mention
  # (a <lexxy-prompt> with one item per member), and the pick goes in as a
  # Member attachment the server records as a Mention.
  def formatted_text_field(form, attribute, project:, **options)
    tag.div class: "formatted-text", data: { controller: "formatted-text", formatted_text_limit_value: Upload.limit,
      action: "lexxy:file-accept->formatted-text#accept lexxy:upload-end->formatted-text#uploaded" } do
      safe_join([
        form.rich_textarea(attribute, **options) { mention_prompt(project) },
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

  private
    def mention_prompt(project)
      items = project.mentionable_members.map do |member|
        tag.lexxy_prompt_item(search: member.name, sgid: member.attachable_sgid) do
          tag.template(member.name, type: "menu") +
            tag.template(render("members/mention", member: member), type: "editor", "content-type": MENTION_TYPE)
        end
      end
      tag.lexxy_prompt(safe_join(items), trigger: "@", name: "mention", "empty-results": "No one on this project by that name")
    end
end
