# For controllers nested under a project: finds it through the access check,
# so a project the member is not on is not found.
#
# A client on the project (v0.4) reaches only the actions a controller opens
# to clients with open_to_clients; every other route under the project is
# not found for them, whatever it shows. Each opened action still finds its
# record and asks Access#see?, which shows a client only what is shown to
# clients.
module ProjectScoped
  extend ActiveSupport::Concern

  included do
    include ReadsNotifications
    class_attribute :client_actions, instance_writer: false, default: [].freeze
    before_action :set_project
  end

  class_methods do
    def open_to_clients(*actions)
      self.client_actions = actions.map(&:to_s).freeze
    end
  end

  private
    def set_project
      @project = access.projects.find(params[:project_id])
      raise ActiveRecord::RecordNotFound if access.client_on?(@project) && !client_actions.include?(action_name)
    end

    # Not found, rather than refused, for a record the member cannot see.
    def require_sight!(record)
      raise ActiveRecord::RecordNotFound unless access.see?(record)
    end
end
