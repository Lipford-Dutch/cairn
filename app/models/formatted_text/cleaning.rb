# What formatted text may hold when it is saved: text, links, the project's
# stored files and @mentions of the project's members. Everything that would
# make a reader's browser fetch something, or name someone, is taken out:
# - any <img> (the editor never writes one; a file is an attachment),
# - an attachment that is not a stored file or a member: a remote image or
#   video from a url attribute, raw content, or one whose record is gone,
# - a mention of anyone not on the project, which becomes the plain text
#   NOT_ON_PROJECT so their name never appears there.
# Whether a stored file may be on the item is FormattedText's validation.
class FormattedText::Cleaning
  NOT_ON_PROJECT = "@(not on this project)".freeze

  def initialize(project)
    @project = project
  end

  # The cleaned HTML of an ActionText::Content.
  def clean(content)
    content.fragment.update do |source|
      source.css("img").each(&:remove)
      source.css(ActionText::Attachment.tag_name).each { |node| clean_attachment(node) }
    end.to_html
  end

  private
    def clean_attachment(node)
      case attachable = ActionText::Attachable.from_node(node)
      when ActiveStorage::Blob
        node.inner_html = ""
      when Member
        node.replace(Nokogiri::XML::Text.new(NOT_ON_PROJECT, node.document)) unless mentionable_ids.include?(attachable.id)
      else
        node.remove
      end
    end

    def mentionable_ids
      @mentionable_ids ||= @project ? @project.mentionable_members.ids : []
    end
end
