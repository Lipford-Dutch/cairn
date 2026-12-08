class AddTemplateAndEnabledToolsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :template, :boolean, null: false, default: false
    add_column :projects, :enabled_tools, :text
  end
end
