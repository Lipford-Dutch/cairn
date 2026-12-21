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

    # A page in the app's frame with a way back (B45); plain text for
    # anything that is not a page.
    def forbidden
      if request.format.html? || request.format.turbo_stream?
        render "shared/not_allowed", formats: :html, content_type: "text/html", status: :forbidden
      else
        render plain: "You are not allowed to do that.", status: :forbidden
      end
    end

    # A notice for the page a redirect lands on. A request made inside a
    # frame (the board's quick-peek drawer) sets none: the frame never shows
    # it, so it would wait and then appear on the board behind, out of place.
    def page_notice(text)
      text unless turbo_frame_request?
    end

    # For the owner's pages. The rule itself lives in the models.
    def require_owner
      raise NotAllowed unless Current.member.owner?
    end
end
