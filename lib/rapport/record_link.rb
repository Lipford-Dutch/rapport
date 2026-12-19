module Rapport
  # Web links for serializers that run without a request, including queued events.
  module RecordLink
    module_function

    def fields(type, id, attributes = {})
      origin = Rails.configuration.x.rapport_url
      return {} unless origin

      anchor = nil
      if type == "Activity"
        anchor = "activity_#{id}"
        type = attributes["subject_type"]
        id = attributes["subject_id"]
        return {} unless %w[Contact Company Deal].include?(type) && id
      end

      routes = Rails.application.routes.url_helpers
      path = case type
      when "Contact" then routes.contact_path(id, anchor: anchor)
      when "Company" then routes.company_path(id, anchor: anchor)
      when "Deal" then routes.deal_path(id, anchor: anchor)
      when "Task" then routes.edit_task_path(id)
      else return {}
      end
      { url: "#{origin}#{path}" }
    end
  end
end
