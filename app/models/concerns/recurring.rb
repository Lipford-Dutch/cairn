# A to-do or card that comes back: finishing it starts the next one, due one
# interval later. recurrence_rule is "none" or one of the intervals below. The
# finished copy gives up its rule, so reopening and finishing it again starts
# nothing more. Todo::Completion and Card::Recurrence decide when to spawn.
module Recurring
  extend ActiveSupport::Concern

  RULES = %w[ none daily weekly biweekly monthly quarterly yearly ].freeze
  LABELS = {
    "daily" => "Repeats daily", "weekly" => "Repeats weekly", "biweekly" => "Repeats every 2 weeks",
    "monthly" => "Repeats monthly", "quarterly" => "Repeats quarterly", "yearly" => "Repeats yearly"
  }.freeze

  included do
    normalizes :recurrence_rule, with: ->(rule) { rule.to_s.strip.downcase.presence || "none" }
    validates :recurrence_rule, inclusion: { in: RULES, message: "is not a repeat we know" }
  end

  # The choices for a form's <select>.
  def self.options
    [ [ "Does not repeat", "none" ] ] + LABELS.map { |rule, label| [ label, rule ] }
  end

  # The date one interval after date.
  def self.shift(date, rule)
    case rule
    when "daily" then date + 1.day
    when "weekly" then date + 1.week
    when "biweekly" then date + 2.weeks
    when "monthly" then date >> 1
    when "quarterly" then date >> 3
    when "yearly" then date >> 12
    else date
    end
  end

  def recurring?
    recurrence_rule.present? && recurrence_rule != "none"
  end

  # "Repeats weekly", or nil.
  def recurrence_label
    LABELS[recurrence_rule]
  end

  # When the next one is due: one interval after this one's due date, or
  # after today when it had none.
  def next_due_on
    Recurring.shift(due_on || Date.current, recurrence_rule)
  end
end
