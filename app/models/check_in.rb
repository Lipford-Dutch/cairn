# A recurring async question on a project (Automatic Check-ins). Both human
# members and coding agents can participate: people are notified on schedule
# via Notifier, and agents read and answer through the HTTP API and MCP.
class CheckIn < ApplicationRecord
  FREQUENCIES = %w[ daily weekdays weekly biweekly monthly ].freeze
  DAY_NAMES = %w[ Sun Mon Tue Wed Thu Fri Sat ].freeze
  ASK_TIME_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :check_in_participants, dependent: :destroy
  has_many :participants, through: :check_in_participants, source: :member
  has_many :answers, class_name: "CheckInAnswer", dependent: :destroy

  normalizes :question, with: ->(text) { text.to_s.squish }
  normalizes :ask_time, with: ->(time) { time.to_s.strip.presence || "09:00" }
  normalizes :timezone, with: ->(zone) { zone.to_s.strip.presence || "UTC" }
  normalizes :days_of_week, with: ->(days) {
    Array(days).flat_map { |value| value.to_s.split(",") }.map(&:strip).reject(&:blank?).uniq.sort.join(",")
  }

  validates :question, presence: true, length: { maximum: 240 }
  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :ask_time, format: { with: ASK_TIME_FORMAT, message: "must be HH:MM (24-hour)" }
  validate :valid_timezone
  validate :valid_days_of_week

  scope :active, -> { where(paused: false) }
  scope :paused, -> { where(paused: true) }
  scope :ordered, -> { order(:paused, :id) }
  # Broad SQL filter (+/- 1 day for timezone offsets); exact check runs in Scheduler#due?.
  scope :due, -> {
    joins(:project)
      .where(paused: false, projects: { archived_at: nil })
      .where("check_ins.next_ask_on IS NOT NULL AND check_ins.next_ask_on <= ?", Date.current + 1.day)
  }

  def self.start(project:, by:, question:, frequency: "weekly", days_of_week: "1", ask_time: "09:00", timezone: "UTC", participant_ids: nil)
    Access.new(by).change!(project)
    check_in = project.check_ins.new(
      created_by: by,
      question: question,
      frequency: frequency,
      days_of_week: days_of_week.presence || "1",
      ask_time: ask_time,
      timezone: timezone
    )
    check_in.next_ask_on = Scheduler.new(check_in).next_ask_on if check_in.valid?
    transaction do
      if check_in.save
        ids = participant_ids.nil? ? eligible_members(project).map(&:id) : participant_ids
        check_in.sync_participants!(ids)
      end
    end
    check_in
  end

  # Who may take part: the team, people and agents. A client never sees a
  # check-in, so is never asked.
  def self.eligible_members(project)
    project.members.active.includes(:owned_by).by_name.select { |member| Access.new(member).team_on?(project) }
  end

  def revise(by:, participant_ids: nil, **attributes)
    Access.new(by).change!(self)
    allowed = attributes.slice(:question, :frequency, :days_of_week, :ask_time, :timezone, :paused)
    assign_attributes(allowed)
    schedule_changed = (changed & %w[ frequency days_of_week ask_time timezone paused ]).any?
    self.next_ask_on = Scheduler.new(self).next_ask_on if !paused? && (schedule_changed || next_ask_on.nil?) && valid?

    transaction do
      return false unless save

      sync_participants!(participant_ids) unless participant_ids.nil?
    end
    true
  end

  def pause!(by:)
    Access.new(by).change!(self)
    update!(paused: true)
  end

  def resume!(by:)
    Access.new(by).change!(self)
    self.paused = false
    self.next_ask_on = Scheduler.new(self).next_ask_on
    save!
  end

  def remove(by:)
    Access.new(by).change!(self)
    destroy!
  end

  # Records or updates a member's answer for asked_on (defaulting to the current round).
  def answer(by:, body:, asked_on: nil)
    Access.new(by).change!(self)
    date = asked_on || current_asked_on
    record = answers.find_or_initialize_by(member: by, asked_on: date)
    record.body = body
    record.edited_by = by
    first = record.new_record?
    transaction do
      # A first answer this round tells a chat linked to the project (Link v1,
      # SPEC §12.4): the question and how many answered, never the answer.
      Link::Outbox.check_in_answered(record, by: by) if record.save && first
    end
    record
  end

  # Idempotently delivers notifications for a due round and advances next_ask_on.
  # Returns the asked_on Date when delivered, or nil if already delivered / not due.
  def deliver!(now: Time.current)
    asked_on = nil
    transaction do
      lock!
      scheduler = Scheduler.new(self)
      next unless scheduler.due?(now: now)

      candidate = scheduler.local_today(now)
      next if last_asked_on.present? && last_asked_on >= candidate

      update!(last_asked_on: candidate, next_ask_on: scheduler.next_ask_on(after: candidate, now: now))
      asked_on = candidate
    end
    Notifier.notify_check_in(self, asked_on: asked_on) if asked_on
    asked_on
  end

  def title
    question
  end

  def parsed_days_of_week
    days_of_week.to_s.split(",").filter_map { |d| Integer(d, 10) if d.match?(/\A[0-6]\z/) }.uniq.sort
  end

  def time_zone
    ActiveSupport::TimeZone[timezone] || ActiveSupport::TimeZone["UTC"]
  end

  def current_asked_on(now: Time.current)
    last_asked_on || Scheduler.new(self).local_today(now)
  end

  # Active participants who still have access to this project (people and agents).
  def active_participants
    participants.active.includes(:owned_by).by_name.select { |member| Access.new(member).see?(self) }
  end

  def participant?(member)
    return false unless member&.active? && Access.new(member).see?(self)

    check_in_participants.exists?(member_id: member.id)
  end

  def unanswered_by?(member, now: Time.current)
    return false if paused? || !participant?(member)

    !answers.exists?(member_id: member.id, asked_on: current_asked_on(now: now))
  end

  def schedule_summary
    days = parsed_days_of_week.map { |d| DAY_NAMES[d] }.join(", ")
    case frequency
    when "daily" then "Every day at #{ask_time}"
    when "weekdays" then "Weekdays at #{ask_time}"
    when "weekly" then "Every #{days.presence || "Mon"} at #{ask_time}"
    when "biweekly" then "Every 2 weeks on #{days.presence || "Mon"} at #{ask_time}"
    when "monthly" then "Monthly at #{ask_time}"
    end
  end

  def sync_participants!(ids)
    wanted = Array(ids).map(&:to_i).uniq
    eligible = self.class.eligible_members(project).map(&:id) & wanted
    check_in_participants.where.not(member_id: eligible).delete_all
    existing = check_in_participants.pluck(:member_id)
    (eligible - existing).each { |member_id| check_in_participants.create!(member_id: member_id) }
  end

  private
    def valid_timezone
      errors.add(:timezone, "is not a recognized time zone") if ActiveSupport::TimeZone[timezone].nil?
    end

    def valid_days_of_week
      tokens = days_of_week.to_s.split(",").reject(&:blank?)
      if tokens.any? { |t| !t.match?(/\A[0-6]\z/) }
        errors.add(:days_of_week, "must contain days 0..6")
      elsif %w[ weekly biweekly ].include?(frequency) && tokens.empty?
        errors.add(:days_of_week, "must include at least one day")
      end
    end
end
