class ApplicationController < ActionController::Base
  include Authentication
  include ViewerTimeZone
  allow_browser versions: :modern

  stale_when_importmap_changes

  rescue_from NotAllowed, with: :forbidden
  before_action :set_client_view

  helper_method :access, :client_view_project
  default_form_builder FieldsHelper::FormBuilder

  private
    # A page made for someone says for whom (signed_in.js), and is not stored by
    # the browser, which would show it again on Back without asking, also after
    # they signed out; kept_page.js does not rely on that. Set last, so it is
    # on the page that says no as well.
    def process_action(*)
      super
      return unless Current.member && response.media_type == "text/html" && !response.redirect?

      response.headers["X-Signed-In"] = Current.member.id.to_s
      response.headers["Cache-Control"] = "no-store"
    end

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
