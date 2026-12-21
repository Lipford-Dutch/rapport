# Lightweight JSON lookup for searchable contact and company combobox pickers.
# Returns at most LIMIT active records so forms never load thousands of options.
class PickersController < ApplicationController
  LIMIT = 20

  def show
    query = params[:q].to_s.strip.first(100)

    results =
      case params[:kind]
      when "contacts" then search_contacts(query)
      when "companies" then search_companies(query)
      else return head :not_found
      end

    render json: { results: results }
  end

  private
    def search_contacts(query)
      scope = Contact.active.includes(:company)
      if query.present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        prefix = "#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        rank = ActiveRecord::Base.sanitize_sql_array([
          "CASE WHEN LOWER(TRIM(first_name || ' ' || COALESCE(last_name, ''))) LIKE ? ESCAPE '\\' THEN 0 ELSE 1 END",
          prefix
        ])
        scope = scope.where(
          "LOWER(first_name) LIKE :q ESCAPE '\\' OR LOWER(COALESCE(last_name, '')) LIKE :q ESCAPE '\\' " \
          "OR LOWER(TRIM(first_name || ' ' || COALESCE(last_name, ''))) LIKE :q ESCAPE '\\' " \
          "OR LOWER(COALESCE(email, '')) LIKE :q ESCAPE '\\' OR LOWER(COALESCE(phone, '')) LIKE :q ESCAPE '\\'",
          q: pattern
        ).order(
          Arel.sql(rank),
          Contact.arel_table[:first_name].lower.asc,
          Contact.arel_table[:last_name].lower.asc,
          id: :asc
        )
      else
        scope = scope.sorted_by("name")
      end

      scope.limit(LIMIT).map do |contact|
        {
          id: contact.id,
          label: contact.full_name,
          subtitle: [ contact.company&.name, contact.email ].compact_blank.join(" · ").presence
        }
      end
    end

    def search_companies(query)
      scope = Company.active
      if query.present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        prefix = "#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        rank = ActiveRecord::Base.sanitize_sql_array([
          "CASE WHEN LOWER(name) LIKE ? ESCAPE '\\' THEN 0 ELSE 1 END",
          prefix
        ])
        scope = scope.where(
          "LOWER(name) LIKE :q ESCAPE '\\' OR LOWER(COALESCE(website, '')) LIKE :q ESCAPE '\\' OR LOWER(COALESCE(phone, '')) LIKE :q ESCAPE '\\'",
          q: pattern
        ).order(
          Arel.sql(rank),
          Company.arel_table[:name].lower.asc,
          id: :asc
        )
      else
        scope = scope.order(Company.arel_table[:name].lower.asc, id: :asc)
      end

      scope.limit(LIMIT).map do |company|
        {
          id: company.id,
          label: company.name,
          subtitle: [ company.website&.sub(/\Ahttps?:\/\//i, ""), company.phone ].compact_blank.join(" · ").presence
        }
      end
    end
end
