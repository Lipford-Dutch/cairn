# Archiving a project, or taking a member off it, rechecks the work
# requested in it (WorkRequest::Rechecking), so an agent no longer on it, or
# a requester who left it, stops being sent work at once.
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
      super.tap { WorkRequest.where(project_id: id).unfinished.find_each(&:recheck!) }
    end
  end
end
