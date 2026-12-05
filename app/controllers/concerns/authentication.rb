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
      head :forbidden unless Current.user&.owner?
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      return unless cookies.signed[:session_id]

      session = Session.includes(:user).find_by(id: cookies.signed[:session_id])
      if session&.user&.active?
        session
      elsif session
        session.destroy
        cookies.delete(:session_id)
        nil
      end
    end

    # Only a page the person asked for is worth returning to: not a form post,
    # and not a piece of a page fetched in the background (the search dialog's
    # results), which would land them on that fragment's page after sign-in.
    def request_authentication
      if request.get? && request.headers["Turbo-Frame"].blank? && !request.xhr?
        session[:return_to_after_authenticating] = request.url
      end
      redirect_to new_session_path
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
        cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      end
    end

    def terminate_session
      Current.session&.destroy
      Current.session = nil
      cookies.delete(:session_id)
      discard_import_in_progress
      reset_session
    end

    def discard_import_in_progress
      Rapport::Importer::Upload.find(session[:import_token])&.destroy
    end
end
