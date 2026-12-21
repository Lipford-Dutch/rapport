class ApplicationController < ActionController::Base
  include Authentication
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from ActionController::InvalidAuthenticityToken, with: :handle_invalid_authenticity_token
  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

  private
    # A record id that does not exist gets a page inside the app, with the
    # sidebar, rather than the static 404 file. Other formats get a bare 404.
    def render_not_found
      if request.format.symbol == :html && authenticated?
        render "errors/not_found", status: :not_found, layout: "application"
      else
        head :not_found
      end
    end

    # A form posted from a stale tab (after signing out and back in elsewhere)
    # gets a plain sentence and a redirect back instead of Rails' stock 422.
    # Unauthenticated requests keep the 422.
    def handle_invalid_authenticity_token
      raise unless authenticated?

      redirect_back fallback_location: root_path,
                    alert: "Your session changed; please try again.",
                    status: :see_other
    end
end
