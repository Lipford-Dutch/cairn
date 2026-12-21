# A due date that is a real date or nothing. Rails turns a date it cannot read
# into nil without a word, which would clear the date someone set; here an
# unreadable one (a typo, 2026-02-30, a list) is an error instead, and the
# saved date stays. An empty value still clears it. A new date must fall in a
# sane range; one saved before that rule is left alone, so the rest of the
# item can still be edited.
module DueDate
  extend ActiveSupport::Concern

  YEAR_RANGE = 2000..2100

  included do
    validate :due_on_readable
  end

  def due_on=(value)
    super(value.nil? || value.is_a?(String) || value.is_a?(Date) ? value : value.to_s)
  end

  private
    def due_on_readable
      raw = due_on_before_type_cast
      if raw.present? && !due_on.is_a?(Date)
        errors.add(:due_on, "must be a date as YYYY-MM-DD")
      elsif due_on_changed? && due_on.is_a?(Date) && !YEAR_RANGE.cover?(due_on.year)
        errors.add(:due_on, "must have a year between #{YEAR_RANGE.begin} and #{YEAR_RANGE.end}")
      end
    end
end
