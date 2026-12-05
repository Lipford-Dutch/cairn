# Archiving a project, or taking a member off it, rechecks the work
# requested in it (WorkRequest::Rechecking), so an agent no longer on it, or
# a requester who left it, stops being sent work at once. Taking a person off
# takes their agents off too, and cancels the agents' work there in the same
# transaction.
module Project::AgentWork
  extend ActiveSupport::Concern

  included do
    prepend Rechecks
  end

  module Rechecks
    def archive!(by:)
      super.tap { WorkRequest.where(project_id: id).unfinished.find_each(&:recheck!) }
    end

    def remove_member!(member, by:)
      transaction do
        super.tap { WorkRequest.where(project_id: id).unfinished.find_each(&:recheck!) }
      end
    end
  end
end
