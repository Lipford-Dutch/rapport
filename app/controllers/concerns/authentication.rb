module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_setup
    before_action :require_authentication
    helper_method :authenticated?, :current_user
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end

    def allow_before_setup(**options)
      skip_before_action :require_setup, **options
    end
  end

  private
    # Says whom an answer is for, so that a page never takes in one for somebody
    # else (app/javascript/signed_in.js).
    def process_action(*)
      super
      response.headers["X-Signed-In-As"] = Current.user&.id&.to_s || "nobody"
      keep_out_of_store if Current.user && response.media_type == "text/html"
    end

    # The browser keeps no copy of a signed-in page that it could show later.
    def keep_out_of_store
      response.headers["Cache-Control"] = "no-store"
    end

    def authenticated?
      resume_session.present?
    end

    def current_user
      Current.user
    end

    def require_setup
      redirect_to setup_path if User.none?
    end

    def require_authentication
      resume_session || request_authentication
    end

    def require_owner
      refuse_as_owner_only unless Current.user&.owner?
    end

    # A member who opens a page only owners may use gets a page in the app that
    # says so, names the owners and offers a way back, still with status 403.
    # JSON, Turbo Stream and other requests keep a bare 403, but not the page a
    # form leads to, such as the one signed in for: Turbo asks for that as it
    # sent the form, a stream or a page.
    def refuse_as_owner_only(reason = nil, title: nil)
      if request.format.symbol == :html || (request.get? && request.format.symbol == :turbo_stream && request.headers["Turbo-Frame"].blank?)
        @refusal_reason = reason
        @refusal_title = title
        @owners = User.owners.active.ordered
        render "errors/owner_only", formats: :html, status: :forbidden, layout: "application"
      else
        head :forbidden
      end
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      value = cookies.signed[Session::COOKIE]
      return unless (session = Session.resume(value))

      # Starts the session's 30 days again, here and in the browser.
      if session.refresh_due?
        session.touch
        write_session_cookie(value)
      end
      session
    end

    def write_session_cookie(value)
      cookies.signed[Session::COOKIE] = {
        value: value, expires: Session::LIFETIME.from_now, httponly: true, same_site: :lax
      }
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url if page_visit?
      redirect_to new_session_path
    end

    # Only a page the person asked for is worth returning to: not a form post,
    # not a piece of a page fetched in the background (the search dialog's
    # results), and not a link fetched ahead because the pointer rests on it.
    # Turbo follows a clicked link with a fetch too, so Sec-Fetch-Mode cannot
    # tell; what a visit asks for (HTML, and no stream) does.
    def page_visit?
      accept = request.headers["Accept"].to_s
      request.get? && !request.xhr? && request.headers["Turbo-Frame"].blank? && !prefetch? &&
        accept.include?("text/html") && !accept.include?("turbo-stream")
    end

    # Turbo sends X-Sec-Purpose; browsers send Sec-Purpose.
    def prefetch?
      %w[X-Sec-Purpose Sec-Purpose].any? { |name| request.headers[name].to_s.start_with?("prefetch") }
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    # The cookie session is emptied on sign-in and sign-out, so nothing one
    # person left in it (an import in progress, for one) reaches the next.
    def start_new_session_for(user)
      return_to = session[:return_to_after_authenticating]
      discard_import_in_progress
      Rapport::Importer::Upload.sweep
      reset_session
      session[:return_to_after_authenticating] = return_to if return_to
      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        write_session_cookie(session.cookie_value)
      end
    end

    def terminate_session
      Current.session&.destroy
      Current.session = nil
      cookies.delete(Session::COOKIE)
      discard_import_in_progress
      reset_session
    end

    def discard_import_in_progress
      Rapport::Importer::Upload.find(session[:import_token])&.destroy
    end
end
