# A path back to the page a form was opened from, taken from a URL the browser
# sent: only its path and query are kept, so it never leaves this app.
module SafeReturnPath
  extend ActiveSupport::Concern

  private
    def safe_return_path(url)
      return nil if url.blank?

      uri = URI.parse(url.to_s)
      path = uri.path.to_s
      return nil unless path.start_with?("/") && !path.start_with?("//")

      uri.query.present? ? "#{path}?#{uri.query}" : path
    rescue URI::InvalidURIError
      nil
    end
end
