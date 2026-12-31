# Signed-in sessions, from the Rails authentication generator. Every page needs
# a session unless its controller allows otherwise. On a new install, with no
# one yet, every page leads to the first-run setup instead of sign-in.
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    # A session is used and so refreshed here; its cookie expires with it.
    def find_session_by_cookie
      Session.from_cookies(cookies).tap do |session|
        set_session_cookie(session) if session&.refreshed?
      end
    end

    def set_session_cookie(session)
      cookies.signed[Session::COOKIE] = { value: session.token, httponly: true, same_site: :lax, expires: session.expires_at }
    end

    def request_authentication
      if Member.first_run?
        redirect_to new_first_run_path
      else
        session[:return_to_after_authenticating] = coded(request.url) if request.get?
        redirect_to new_session_path
      end
    end

    # An address as a browser writes it. It is given to us as it came, and letters
    # that came uncoded cannot go into a page or a session.
    def coded(address)
      address.b.gsub(/[^\x21-\x7e]/n) { |byte| format("%%%02X", byte.ord) }
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    def start_new_session_for(member)
      member.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        set_session_cookie(session)
      end
    end

    def terminate_session
      Current.session.destroy
      cookies.delete(Session::COOKIE)
      # "View as client" ends with the sign-in it was switched on in.
      session.delete(:client_view)
    end
end
