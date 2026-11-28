# Tells everyone viewing a project's to-do lists to refresh once a change is
# saved. The broadcast carries no content, only "refresh", so each browser
# fetches the page again as its own member and the access check decides what
# it sees. Included by TodoList and Todo.
module TodoList::LiveUpdates
  extend ActiveSupport::Concern

  included do
    after_commit :broadcast_todo_lists_refresh
  end

  # The stream a page showing this project's lists listens on.
  def self.stream(project)
    [ project, :todo_lists ]
  end

  private
    def broadcast_todo_lists_refresh
      Turbo::StreamsChannel.broadcast_refresh_to(*TodoList::LiveUpdates.stream(project))
    end
end
