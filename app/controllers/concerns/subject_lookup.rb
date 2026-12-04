# Finds the contact, company or deal a nested activity or task belongs to,
# from the route's own id parameter (never from a user-supplied class name).
module SubjectLookup
  extend ActiveSupport::Concern

  SUBJECT_PARAMS = { deal_id: Deal, contact_id: Contact, company_id: Company }.freeze

  private
    def find_subject
      SUBJECT_PARAMS.each do |param, model|
        return model.find(params[param]) if params[param].present?
      end
      nil
    end
end
