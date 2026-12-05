# Formatted text on an item (a card's description, a to-do's notes, a message
# or note's body, a comment's body) and what it carries: attached files and
# @mentions. One mechanism for all five, declared with
#
#   has_formatted_text :description
#
# Saving cleans the text first (FormattedText::Cleaning): no images from
# anywhere but a stored file, no remote attachments, no names of people not
# on the project.
# Files: each one in the text must be allowed on the item (Upload.allowed_on?).
# Mentions: saved as Mention rows for every mentioned member who can see the
# item, so a mention in a draft is recorded only once it is published. Set
# #edited_by before saving to record who did the mentioning.
module FormattedText
  extend ActiveSupport::Concern

  included do
    class_attribute :formatted_text_name, instance_writer: false
    attr_accessor :edited_by

    has_many :mentions, as: :source, dependent: :delete_all

    before_validation :clean_formatted_text
    validate :files_allowed_here
    after_save :record_mentions, if: :mentions_may_change?
  end

  class_methods do
    # max: the most characters of text it may hold (its markup may be up to
    # ten times that), checked on save from the web and the API alike.
    def has_formatted_text(name, max: nil)
      has_rich_text name
      self.formatted_text_name = name
      validate { formatted_text_within(max) } if max
    end
  end

  # The rich text record, or nil when there is none (unlike the attribute
  # reader, this does not build an empty one).
  def formatted_text
    public_send(:"rich_text_#{formatted_text_name}")
  end

  # The members mentioned in the text, whether or not they can see it.
  def mentioned_members
    attachables.grep(Member).uniq
  end

  # Brings the recorded mentions in line with the text.
  def record_mentions
    wanted = mentioned_members.select { |member| member.active? && Access.new(member).see?(self) }
    mentions.where.not(member_id: wanted.map(&:id)).delete_all
    known = mentions.pluck(:member_id)
    wanted.reject { |member| known.include?(member.id) }.each do |member|
      mentions.create!(member: member, project: project, mentioned_by: edited_by)
    end
  end

  private
    def formatted_text_within(max)
      html = formatted_text&.body&.to_html.to_s
      return if html.bytesize <= max * 10 && formatted_text&.to_plain_text.to_s.length <= max

      errors.add(formatted_text_name, "is too long (at most #{max.to_fs(:delimited)} characters)")
    end

    def clean_formatted_text
      text = formatted_text
      return unless text&.body.present? && (text.new_record? || text.changed?)

      cleaned = FormattedText::Cleaning.new(project).clean(text.body)
      text.body = cleaned if cleaned != text.body.to_html
    end

    # The text changed, or a draft was just published (so others can see it).
    def mentions_may_change?
      text = formatted_text
      (text && (text.changed? || text.saved_changes?)) || (has_attribute?(:published_at) && saved_change_to_published_at?)
    end

    def attachables
      formatted_text&.body&.attachables || []
    end

    def files_allowed_here
      attachables.grep(ActiveStorage::Blob).each do |blob|
        next if Upload.allowed_on?(blob, self, by: edited_by)

        errors.add(formatted_text_name, "has a file that cannot be attached here: #{blob.filename}")
      end
    end
end
