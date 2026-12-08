# For controllers under a project's to-do lists: finds lists and to-dos only
# within the project, which ProjectScoped already found through the access check.
module TodoListScoped
  extend ActiveSupport::Concern

  included do
    include ProjectScoped
  end

  private
    def project_todo_lists
      TodoList.where(project: @project)
    end

    def find_todo_list(id)
      project_todo_lists.find(id)
    end

    def find_todo(id)
      Todo.in_project(@project).not_trashed.find(id)
    end
end
