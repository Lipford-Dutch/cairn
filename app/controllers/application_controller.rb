class ApplicationController < ActionController::Base
  include Authentication
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from NotAllowed, with: :forbidden

  helper_method :access

  private
    # The one access check for the member signed in. Find records through
    # access.projects so a project you are not on is a 404, not a 403.
    def access
      @access ||= Access.new(Current.member)
    end

    def forbidden
      render plain: "You are not allowed to do that.", status: :forbidden
    end

    # For the owner's pages. The rule itself lives in the models.
    def require_owner
      raise NotAllowed unless Current.member.owner?
    end
end
