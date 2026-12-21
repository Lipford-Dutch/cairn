# The Notes tool merges into Docs & Files: a project that had either turned
# on has Docs & Files on, and "notes" leaves the stored list. A project with
# every tool on stores nil and is left alone.
class MergeNotesToolIntoDocsAndFiles < ActiveRecord::Migration[8.1]
  class Project < ActiveRecord::Base
    self.table_name = "projects"
  end

  def up
    Project.where("enabled_tools LIKE ?", "%\"notes\"%").find_each do |project|
      tools = JSON.parse(project.enabled_tools)
      tools = tools.map { |key| key == "notes" ? "vault" : key }.uniq
      project.update_columns(enabled_tools: (tools == ::Project::TOOLS ? nil : tools.to_json))
    end
  end

  def down
  end
end
