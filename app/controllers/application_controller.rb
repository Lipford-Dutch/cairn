class ApplicationController < ActionController::Base
  include Authentication
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from NotAllowed, with: :forbidden
  before_action :set_client_view

  helper_method :access, :client_view_project

  private
    # The one access check for the member signed in. Find records through
    # access.projects so a project you are not on is a 404, not a 403.
    def access
      @access ||= Access.new(Current.member)
    end

    # A "View as client" switched on in this browser goes into every Access
    # built for the person in this request (Access#initialize).
    def set_client_view
      Current.client_view_id = client_view_id
    end

    # The project this browser is looking at as a client, if any.
    def client_view_project
      return unless client_view_id && Current.member

      @client_view_project ||= Project.find_by(id: client_view_id).then { |project| project if access.client_view?(project) }
    end

    # Kept with the member it was switched on for, so it never carries over
    # to someone else signing in on the same browser.
    def client_view_id
      view = session[:client_view]
      view["project_id"] if view.is_a?(Hash) && Current.member && view["member_id"] == Current.member.id
    end

    def forbidden
      render plain: "You are not allowed to do that.", status: :forbidden
    end

    # For the owner's pages. The rule itself lives in the models.
    def require_owner
      raise NotAllowed unless Current.member.owner?
    end
end
