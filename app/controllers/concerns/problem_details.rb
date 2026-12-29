module ProblemDetails
  private
    def render_problem(status:, title:, detail:, type: nil, errors: nil)
      code = Rack::Utils.status_code(status)
      payload = {
        type: type || "urn:rapport:problem:#{code}",
        title: title,
        status: code,
        detail: detail,
        instance: request.fullpath
      }
      payload[:errors] = errors if errors.present?
      render json: payload, status: code, content_type: "application/problem+json"
    end
end
