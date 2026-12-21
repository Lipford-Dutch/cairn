# An announcement or a discussion on a project's message board. Listed newest
# first, with pinned messages above the rest.
class Message < ApplicationRecord
  CATEGORIES = %w[ announcement decision pitch question fyi ].freeze
  CATEGORY_LABELS = {
    "announcement" => "Announcement",
    "decision" => "Decision",
    "pitch" => "Pitch",
    "question" => "Question",
    "fyi" => "FYI"
  }.freeze

  include Writing, Message::Pinning
  include Writing::Activity
  include Searchable
  include Votable, Reactable, Subscribable, Shareable
  include Backlinkable
  include Trashable

  normalizes :category, with: ->(value) { value.to_s.strip.downcase.presence }

  validates :category, inclusion: { in: CATEGORIES }, allow_nil: true

  scope :newest_first, -> { order(published_at: :desc, id: :desc) }
  scope :in_category, ->(category) { CATEGORIES.include?(category.to_s) ? where(category: category.to_s) : all }

  def self.write(project:, by:, title:, body: nil, draft: false, category: nil, notify_member_ids: :default)
    Access.new(by).change!(project)
    record = new(project: project, author: by, title: title, body: body, category: category, edited_by: by)
    recipients = []
    unless draft
      recipients = record.resolve_notify_recipients(notify_member_ids, by: by)
      record.published_at = Time.current
      record.notified_count = recipients.size
    end
    if record.save && !draft && recipients.any?
      record.queue_publish_notifications(recipients, by: by)
    end
    record
  end

  def revise(by:, publish: false, notify_member_ids: :default, **attributes)
    Access.new(by).change!(self)
    recipients = []
    publishing = false
    saved = transaction do
      lock! if publish && draft? && persisted?
      body_before = body&.body&.to_html
      assign_attributes(attributes.slice(:title, :body, :category))
      edited = changed? || body&.body&.to_html != body_before
      publishing = publish && draft?
      if publishing
        recipients = resolve_notify_recipients(notify_member_ids, by: by)
        self.published_at ||= Time.current
        self.notified_count = recipients.size
      end
      self.edited_by = by
      if edited
        self.last_edited_by = by
        self.edited_at = Time.current
      end
      save.tap do |ok|
        comments.each(&:record_mentions) if ok && publishing
      end
    end
    queue_publish_notifications(recipients, by: by) if saved && publishing && recipients.any?
    saved
  end

  def category_label
    CATEGORY_LABELS[category]
  end

  # Active human members on the project who can be notified when publishing:
  # the team, and clients too when the message is shown to them.
  def notifiable_members(excluding: nil)
    on_project = visible_to_clients? ? project.memberships : project.memberships.team
    scope = Member.active.person.where(id: on_project.select(:member_id)).by_name
    excluding ? scope.where.not(id: excluding.id) : scope
  end

  # Those chosen who will be told. Drawn from notifiable_members, which
  # holds only people who will see the message, so notified_count counts the
  # notices the Notifier makes, not the boxes ticked.
  def resolve_notify_recipients(notify_member_ids, by:)
    pool = notifiable_members(excluding: by)
    return pool.to_a if notify_member_ids == :default

    ids = Array(notify_member_ids).compact_blank.map(&:to_i).uniq
    return [] if ids.empty?

    pool.where(id: ids).to_a
  end

  def queue_publish_notifications(recipients, by:)
    ids = recipients.map(&:id)
    ActiveRecord.after_all_transactions_commit do
      NotifyPublishedJob.perform_later(self, ids, by)
    end
  end
end
