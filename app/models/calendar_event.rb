# A scheduled event in a project: a title, start/end times (or all-day), optional
# location, URL, recurrence rule, attendees, and formatted description.
# Supports comments, reactions, subscriptions, and full-text search.
class CalendarEvent < ApplicationRecord
  include FormattedText, Commentable, Reactable, Subscribable, Searchable

  RECURRENCE_RULES = %w[ none daily weekly biweekly monthly yearly ].freeze
  RECURRENCE_LABELS = {
    "none" => "Does not repeat",
    "daily" => "Daily",
    "weekly" => "Weekly",
    "biweekly" => "Every 2 weeks",
    "monthly" => "Monthly",
    "yearly" => "Yearly"
  }.freeze

  # A date outside these, or an event longer than MAX_SPAN, is a typo, and
  # one that would cost the calendar a great deal to draw.
  YEARS = (1970..2100)
  MAX_SPAN = 5.years

  Occurrence = Data.define(:event, :starts_at, :ends_at) do
    def all_day?
      event.all_day?
    end

    def start_date
      starts_at.to_date
    end

    def end_date
      ends_at.to_date
    end

    def multi_day?
      end_date > start_date
    end

    def dates
      (start_date..end_date).to_a
    end
  end

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :calendar_event_attendees, dependent: :destroy
  has_many :attendees, through: :calendar_event_attendees, source: :member

  has_formatted_text :description, max: Writing::MAX_LENGTH

  normalizes :title, with: ->(title) { title.squish }
  normalizes :location, with: ->(text) { text.strip.presence }
  normalizes :url, with: ->(text) { text.strip.presence }

  validates :title, presence: true, length: { maximum: 200 }
  validates :starts_at, presence: true
  validates :ends_at, presence: true
  validates :location, length: { maximum: 200 }
  validates :url, length: { maximum: 2000 }
  validates :recurrence_rule, inclusion: { in: RECURRENCE_RULES }
  validate :dates_within_years
  validate :ends_at_not_before_starts_at
  validate :span_not_too_long
  validate :ends_before_it_repeats
  validate :url_must_be_http_or_https
  validate :recurrence_until_not_before_start

  scope :in_project, ->(project) { where(project: project) }
  scope :chronological, -> { order(:starts_at, :ends_at, :id) }

  # Schedules a new event in a project. Returns the event (unsaved with errors if invalid).
  def self.schedule(project:, by:, **attributes)
    Access.new(by).change!(project)
    event = project.calendar_events.new(created_by: by, edited_by: by)
    event.assign_event_attributes(attributes)
    event.tell_added_attendees(by: by) if event.errors.empty? && event.save
    event
  end

  # Updates an existing event. Returns true on save, false with errors otherwise.
  def revise(by:, **attributes)
    Access.new(by).change!(self)
    self.edited_by = by
    assign_event_attributes(attributes)
    return false if errors.any?

    save.tap { |saved| tell_added_attendees(by: by) if saved }
  end

  # Tells each person just added as an attendee, except whoever added them,
  # in their inbox and the ways they chose for things given to them.
  def tell_added_attendees(by:)
    added = Array(@added_attendees)
    @added_attendees = nil
    path = Rails.application.routes.url_helpers.project_calendar_event_path(project, self)
    body = "#{by&.display_name || "Someone"} added you to this event"
    added.each do |member|
      next unless member.person? && member.active? && member != by && Access.new(member).see?(self)

      Notification.deliver(Notifier::Notice.new(member: member, kind: "assigned", subject: self, title: title, body: body, path: path), actor: by)
    end
  end

  def remove(by:)
    Access.new(by).change!(self)
    destroy!
  end

  def recurring?
    recurrence_rule != "none"
  end

  def multi_day?
    starts_at.present? && ends_at.present? && ends_at.to_date > starts_at.to_date
  end

  def recurrence_label
    RECURRENCE_LABELS.fetch(recurrence_rule, "Does not repeat")
  end

  def assignable_members
    Member.active.where(id: project.memberships.team.select(:member_id)).by_name
  end

  # Expands this event into concrete Occurrence objects overlapping [range_start, range_end].
  def occurrences_between(range_start, range_end)
    return [] if starts_at.blank? || ends_at.blank? || range_end < range_start

    range_start = range_start.to_date
    range_end = range_end.to_date
    duration = ends_at - starts_at
    span_days = (ends_at.to_date - starts_at.to_date).to_i

    unless recurring?
      return [] if starts_at.to_date > range_end || ends_at.to_date < range_start

      return [ Occurrence.new(event: self, starts_at: starts_at, ends_at: ends_at) ]
    end

    limit_date = recurrence_until ? [ recurrence_until, range_end ].min : range_end
    return [] if starts_at.to_date > limit_date

    step_index = initial_step_index(range_start - span_days)
    results = []

    loop do
      occ_start = advance_occurrence(step_index)
      break if occ_start.to_date > limit_date

      # A day is not always 24 hours long, so an all-day event ends by date.
      occ_end = all_day? ? occ_start.advance(days: span_days).end_of_day : occ_start + duration
      if occ_end.to_date >= range_start && occ_start.to_date <= range_end
        results << Occurrence.new(event: self, starts_at: occ_start, ends_at: occ_end)
      end
      step_index += 1
    end

    results
  end

  def assign_event_attributes(attributes)
    attrs = attributes.slice(
      :title, :description, :starts_at, :ends_at, :all_day,
      :location, :url, :recurrence_rule, :recurrence_until, :attendee_ids
    )
    attendee_ids = attrs.delete(:attendee_ids)
    has_attendee_ids = attributes.key?(:attendee_ids)

    assign_attributes(attrs)
    normalize_all_day_bounds!

    if has_attendee_ids
      ids = Array(attendee_ids).compact_blank
      unless ids.all? { |id| id.is_a?(Integer) || id.to_s.match?(/\A\d+\z/) }
        errors.add(:attendees, "must be given as member ids")
        return
      end
      ids = ids.map(&:to_i).uniq
      members = assignable_members.where(id: ids).to_a
      if members.size != ids.size
        errors.add(:attendees, "must be people on this project")
        return
      end
      @added_attendees = members - attendees.to_a
      self.attendees = members
    end
  end

  private
    def normalize_all_day_bounds!
      return unless all_day? && starts_at.present?

      self.starts_at = starts_at.beginning_of_day
      self.ends_at = (ends_at.presence || starts_at).end_of_day
    end

    def ends_at_not_before_starts_at
      return if starts_at.blank? || ends_at.blank?

      errors.add(:ends_at, "cannot be before the start time") if ends_at < starts_at
    end

    def dates_within_years
      %i[ starts_at ends_at recurrence_until ].each do |field|
        value = public_send(field)
        errors.add(field, "must be between #{YEARS.first} and #{YEARS.last}") if value && !YEARS.cover?(value.year)
      end
    end

    def span_not_too_long
      return if starts_at.blank? || ends_at.blank?

      errors.add(:ends_at, "cannot be more than #{MAX_SPAN.inspect} after the start") if ends_at > starts_at + MAX_SPAN
    end

    def ends_before_it_repeats
      return if starts_at.blank? || ends_at.blank? || !RECURRENCE_RULES.include?(recurrence_rule) || !recurring?

      errors.add(:ends_at, "must come before it repeats (#{recurrence_label.downcase})") if ends_at > advance_occurrence(1)
    end

    def url_must_be_http_or_https
      return if url.blank?

      uri = URI.parse(url)
      unless (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
        errors.add(:url, "must be an http:// or https:// URL")
      end
    rescue URI::InvalidURIError
      errors.add(:url, "must be a valid http:// or https:// URL")
    end

    def recurrence_until_not_before_start
      return if recurrence_until.blank? || starts_at.blank?

      errors.add(:recurrence_until, "cannot be before the event start date") if recurrence_until < starts_at.to_date
    end

    def initial_step_index(earliest_start_date)
      base_date = starts_at.to_date
      return 0 if earliest_start_date <= base_date

      days_diff = (earliest_start_date - base_date).to_i
      case recurrence_rule
      when "daily" then days_diff
      when "weekly" then days_diff / 7
      when "biweekly" then days_diff / 14
      when "monthly"
        months = (earliest_start_date.year - base_date.year) * 12 + (earliest_start_date.month - base_date.month)
        [ months - 1, 0 ].max
      when "yearly"
        [ earliest_start_date.year - base_date.year - 1, 0 ].max
      else 0
      end
    end

    def advance_occurrence(step_index)
      return starts_at if step_index <= 0

      case recurrence_rule
      when "daily" then starts_at.advance(days: step_index)
      when "weekly" then starts_at.advance(weeks: step_index)
      when "biweekly" then starts_at.advance(weeks: step_index * 2)
      when "monthly" then starts_at.advance(months: step_index)
      when "yearly" then starts_at.advance(years: step_index)
      else starts_at
      end
    end
end
