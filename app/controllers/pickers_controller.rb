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
      when "subjects" then search_subjects(query)
      else return head :not_found
      end

    render json: { results: results }
  end

  private
    def search_contacts(query, limit: LIMIT)
      scope = Contact.active.includes(:company)
      if query.present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        prefix = "#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        rank = ActiveRecord::Base.sanitize_sql_array([
          "CASE WHEN LOWER(TRIM(first_name || ' ' || COALESCE(last_name, ''))) LIKE ? ESCAPE '\\' THEN 0 ELSE 1 END",
          prefix
        ])
        clauses = [
          "LOWER(first_name) LIKE :q ESCAPE '\\'",
          "LOWER(COALESCE(last_name, '')) LIKE :q ESCAPE '\\'",
          "LOWER(TRIM(first_name || ' ' || COALESCE(last_name, ''))) LIKE :q ESCAPE '\\'",
          "LOWER(COALESCE(email, '')) LIKE :q ESCAPE '\\'",
          "LOWER(COALESCE(phone, '')) LIKE :q ESCAPE '\\'"
        ]
        binds = { q: pattern }
        append_phone_digit_clauses(clauses, binds, query)
        scope = scope.where(clauses.join(" OR "), binds).order(
          Arel.sql(rank),
          Contact.arel_table[:first_name].lower.asc,
          Contact.arel_table[:last_name].lower.asc,
          id: :asc
        )
      else
        scope = scope.sorted_by("name")
      end

      scope.limit(limit).map do |contact|
        {
          id: contact.id,
          label: contact.full_name,
          subtitle: [ contact.company&.name, contact.email ].compact_blank.join(" · ").presence
        }
      end
    end

    def search_companies(query, limit: LIMIT)
      scope = Company.active
      if query.present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        prefix = "#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        rank = ActiveRecord::Base.sanitize_sql_array([
          "CASE WHEN LOWER(name) LIKE ? ESCAPE '\\' THEN 0 ELSE 1 END",
          prefix
        ])
        clauses = [
          "LOWER(name) LIKE :q ESCAPE '\\'",
          "LOWER(COALESCE(website, '')) LIKE :q ESCAPE '\\'",
          "LOWER(COALESCE(phone, '')) LIKE :q ESCAPE '\\'"
        ]
        binds = { q: pattern }
        append_phone_digit_clauses(clauses, binds, query)
        scope = scope.where(clauses.join(" OR "), binds).order(
          Arel.sql(rank),
          Company.arel_table[:name].lower.asc,
          id: :asc
        )
      else
        scope = scope.order(Company.arel_table[:name].lower.asc, id: :asc)
      end

      scope.limit(limit).map do |company|
        {
          id: company.id,
          label: company.name,
          subtitle: [ company.website&.sub(/\Ahttps?:\/\//i, ""), company.phone ].compact_blank.join(" · ").presence
        }
      end
    end

    def search_deals(query, limit: LIMIT)
      scope = Deal.active.includes(:stage)
      if query.present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        prefix = "#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
        rank = ActiveRecord::Base.sanitize_sql_array([
          "CASE WHEN LOWER(name) LIKE ? ESCAPE '\\' THEN 0 ELSE 1 END",
          prefix
        ])
        scope = scope.where("LOWER(name) LIKE :q ESCAPE '\\'", q: pattern)
          .order(Arel.sql(rank), Deal.arel_table[:name].lower.asc, id: :asc)
      else
        scope = scope.order(Deal.arel_table[:name].lower.asc, id: :asc)
      end

      scope.limit(limit).map do |deal|
        {
          id: deal.id,
          label: deal.name,
          subtitle: deal.stage&.name
        }
      end
    end

    def search_subjects(query)
      per_kind = 7
      contacts = search_contacts(query, limit: per_kind).map do |item|
        item.merge(id: "Contact:#{item[:id]}", subtitle: [ "Contact", item[:subtitle] ].compact_blank.join(" · "))
      end
      deals = search_deals(query, limit: per_kind).map do |item|
        item.merge(id: "Deal:#{item[:id]}", subtitle: [ "Deal", item[:subtitle] ].compact_blank.join(" · "))
      end
      companies = search_companies(query, limit: per_kind).map do |item|
        item.merge(id: "Company:#{item[:id]}", subtitle: [ "Company", item[:subtitle] ].compact_blank.join(" · "))
      end
      (contacts + deals + companies).first(LIMIT)
    end

    def append_phone_digit_clauses(clauses, binds, query)
      Rapport::Search.phone_query_digits(query.unicode_normalize(:nfkc)).each_with_index do |digits, idx|
        key = :"phone_digits_#{idx}"
        clauses << "#{DuplicateDetectable::STRIPPED_PHONE_SQL} LIKE :#{key} ESCAPE '\\'"
        binds[key] = "%#{ActiveRecord::Base.sanitize_sql_like(digits)}%"
      end
    end
end
