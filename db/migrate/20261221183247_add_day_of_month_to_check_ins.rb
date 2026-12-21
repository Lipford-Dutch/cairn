# A monthly check-in asks on a day of the month, kept from month to month
# (the 31st is the last day in a shorter month). Monthly check-ins made
# before take the day they were made on, in their own time zone.
class AddDayOfMonthToCheckIns < ActiveRecord::Migration[8.1]
  class CheckIn < ActiveRecord::Base
    self.table_name = "check_ins"
  end

  def up
    add_column :check_ins, :day_of_month, :integer
    CheckIn.reset_column_information
    CheckIn.where(frequency: "monthly", day_of_month: nil).find_each do |check_in|
      zone = ActiveSupport::TimeZone[check_in.timezone] || ActiveSupport::TimeZone["UTC"]
      check_in.update_columns(day_of_month: check_in.created_at.in_time_zone(zone).day)
    end
  end

  def down
    remove_column :check_ins, :day_of_month
  end
end
