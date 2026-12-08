# A piece of writing in a project: a message or a note. It has a title and a
# formatted body, belongs to its author, and starts as a draft or published.
# A draft is seen only by its author (Access asks #draft? and #author_id);
# publishing cannot be undone. Edits record who last edited and when; a
# published note also keeps its earlier versions (Note::History).
module Writing
  extend ActiveSupport::Concern

  # The most characters a message's or note's body may hold.
  MAX_LENGTH = 50_000

  included do
    include FormattedText, Commentable

    belongs_to :project
    belongs_to :author, class_name: "Member"
    belongs_to :last_edited_by, class_name: "Member", optional: true
    has_formatted_text :body, max: Writing::MAX_LENGTH

    normalizes :title, with: ->(title) { title.squish }
    validates :title, presence: true, length: { maximum: 200 }

    scope :published, -> { where.not(published_at: nil).where(trashed_at: nil) }
    scope :drafts, -> { where(published_at: nil, trashed_at: nil) }
    # What a member may see: everything published and their own drafts. Ask
    # through Access#readable rather than calling this directly.
    scope :visible_to, ->(member) { where(trashed_at: nil).where.not(published_at: nil).or(where(trashed_at: nil, author: member)) }
  end

  class_methods do
    # Writes a new one in a project, published unless draft is true. Returns
    # the record, unsaved with errors when the details are invalid. A note
    # may be written into a folder of the project's Docs & Files.
    def write(project:, by:, title:, body: nil, draft: false, folder: nil)
      Access.new(by).change!(project)
      record = new(project: project, author: by, title: title, body: body, edited_by: by)
      record.folder = folder if folder
      record.published_at = Time.current unless draft
      record.save
      record
    end
  end

  def draft?
    published_at.nil?
  end

  # Edits the title or body, and publishes a draft when publish is true.
  # Returns false with errors when invalid. A draft being published is read
  # afresh under the write lock (lock!), so two publishing it at once publish
  # it, and record it, once.
  def revise(by:, publish: false, **attributes)
    Access.new(by).change!(self)
    transaction do
      lock! if publish && draft? && persisted?
      body_before = body&.body&.to_html
      assign_attributes(attributes.slice(:title, :body))
      edited = changed? || body&.body&.to_html != body_before
      publishing = publish && draft?
      self.published_at ||= Time.current if publish
      self.edited_by = by
      if edited
        self.last_edited_by = by
        self.edited_at = Time.current
      end
      save.tap do |saved|
        # Mentions in comments on a draft are recorded once others can see them.
        comments.each(&:record_mentions) if saved && publishing
      end
    end
  end

  def edited?
    edited_at.present?
  end
end
