# Archiving a to-do list rechecks the work requested on its to-dos
# (WorkRequest::Rechecking), which cancels it.
module TodoList::AgentWork
  extend ActiveSupport::Concern

  included do
    prepend Rechecks
  end

  module Rechecks
    def archive!(by:)
      super.tap { WorkRequest.where(item_type: "Todo", item_id: todos.select(:id)).unfinished.find_each(&:recheck!) }
    end
  end
end
