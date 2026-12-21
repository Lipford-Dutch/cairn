class AddHiddenToHillChartPoints < ActiveRecord::Migration[8.1]
  def change
    add_column :hill_chart_points, :hidden, :boolean, default: false, null: false
  end
end
