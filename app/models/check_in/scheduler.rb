# Computes when a CheckIn is next due and whether its scheduled date/time has
# arrived in its configured timezone. A monthly check-in asks on its day of
# the month, or the month's last day when the month is shorter, and goes back
# to its day the month after (the 31st: Jan 31, Feb 28, Mar 31).
class CheckIn::Scheduler
  WEEKDAYS = (1..5).freeze

  def initialize(check_in)
    @check_in = check_in
  end

  def local_today(now = Time.current)
    now.in_time_zone(check_in.time_zone).to_date
  end

  def due?(now: Time.current)
    return false if check_in.paused? || check_in.project.archived? || check_in.next_ask_on.nil?

    local_now = now.in_time_zone(check_in.time_zone)
    today = local_now.to_date
    return false if check_in.last_asked_on.present? && check_in.last_asked_on >= today

    if check_in.next_ask_on < today
      true
    elsif check_in.next_ask_on == today
      local_now.strftime("%H:%M") >= check_in.ask_time
    else
      false
    end
  end

  def next_ask_on(after: nil, now: Time.current)
    if after
      advance_after(after)
    else
      first_from(now)
    end
  end

  private
    attr_reader :check_in

    def days
      parsed = check_in.parsed_days_of_week
      parsed.empty? ? [ 1 ] : parsed
    end

    def first_from(now)
      local_now = now.in_time_zone(check_in.time_zone)
      start = local_now.strftime("%H:%M") < check_in.ask_time ? local_now.to_date : local_now.to_date + 1.day

      case check_in.frequency
      when "daily" then start
      when "monthly" then monthly_on_or_after(start, check_in.day_of_month || start.day)
      when "weekdays" then next_matching_wday(start, WEEKDAYS)
      when "weekly", "biweekly" then next_matching_wday(start, days)
      end
    end

    def advance_after(date)
      case check_in.frequency
      when "daily" then date + 1.day
      when "weekdays" then next_matching_wday(date + 1.day, WEEKDAYS)
      when "weekly" then next_matching_wday(date + 1.day, days)
      when "biweekly" then advance_biweekly(date)
      when "monthly" then monthly_on_or_after(date + 1.day, check_in.day_of_month || date.day)
      end
    end

    # The first date on or after date that falls on day, or on the last day
    # of a month shorter than that.
    def monthly_on_or_after(date, day)
      candidate = day_in_month(date, day)
      candidate >= date ? candidate : day_in_month(date.next_month.beginning_of_month, day)
    end

    def day_in_month(date, day)
      Date.new(date.year, date.month, [ day, Time.days_in_month(date.month, date.year) ].min)
    end

    def advance_biweekly(date)
      later_same_week = days.find { |wday| wday > date.wday }
      if later_same_week
        date + (later_same_week - date.wday).days
      else
        week_start = date - date.wday.days
        week_start + 14.days + days.first.days
      end
    end

    def next_matching_wday(start_date, allowed_wdays)
      date = start_date
      date += 1.day until allowed_wdays.include?(date.wday)
      date
    end
end
