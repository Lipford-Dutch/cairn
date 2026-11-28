# A piece of writing in a project: a message or a note. It has a title and a
# formatted body, belongs to its author, and starts as a draft or published.
# A draft is seen only by its author (Access asks #draft? and #author_id);
# publishing cannot be undone. Edits keep no history, only who last edited
# and when.
module Writing
  extend ActiveSupport::Concern

  included do
    belongs_to :project
    belongs_to :author, class_name: "Member"
    belongs_to :last_edited_by, class_name: "Member", optional: true
    has_rich_text :body

    normalizes :title, with: ->(title) { title.squish }
    validates :title, presence: true, length: { maximum: 200 }

    scope :published, -> { where.not(published_at: nil) }
    scope :drafts, -> { where(published_at: nil) }
    # What a member may see: everything published and their own drafts. Ask
    # through Access#readable rather than calling this directly.
    scope :visible_to, ->(member) { published.or(where(author: member)) }
  end

  class_methods do
    # Writes a new one in a project, published unless draft is true. Returns
    # the record, unsaved with errors when the details are invalid.
    def write(project:, by:, title:, body: nil, draft: false)
      Access.new(by).change!(project)
      record = new(project: project, author: by, title: title, body: body)
      record.published_at = Time.current unless draft
      record.save
      record
    end
  end

  def draft?
    published_at.nil?
  end

  # Edits the title or body, and publishes a draft when publish is true.
  # Returns false with errors when invalid.
  def revise(by:, publish: false, **attributes)
    Access.new(by).change!(self)
    body_before = body&.body&.to_html
    assign_attributes(attributes.slice(:title, :body))
    edited = changed? || body&.body&.to_html != body_before
    self.published_at ||= Time.current if publish
    if edited
      self.last_edited_by = by
      self.edited_at = Time.current
    end
    save
  end

  def edited?
    edited_at.present?
  end
end
