module Rapport
  module Records
    # Simple name-match search behind one method so M5 can wire Rapport::Search
    # in a rebase round without changing MCP or CLI callers.
    module Search
      SEARCHABLE_TYPES = %w[contact company deal task activity].freeze

      module_function

      def call(query, types: nil, limit: DEFAULT_LIMIT)
        term = query.to_s.strip
        return [] if term.empty?

        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(term.downcase)}%"
        bounded = clamp_limit(limit)
        selected = resolve_types(types)

        results = []
        selected.each do |type|
          remaining = bounded - results.length
          break if remaining <= 0

          matching_records(type, pattern, remaining).each do |record|
            results << { type: type, record: record.to_cli_hash }
          end
        end
        results
      end

      def resolve_types(types)
        return SEARCHABLE_TYPES if types.nil? || Array(types).empty?

        Array(types).filter_map do |t|
          Records.canonical_type(t)
        rescue Error
          nil
        end.uniq
      end

      def matching_records(type, pattern, limit)
        case type
        when "contact"
          Contact.active.includes(:company, :tags)
            .where("LOWER(first_name) LIKE :p OR LOWER(COALESCE(last_name, '')) LIKE :p OR LOWER(COALESCE(email, '')) LIKE :p", p: pattern)
            .order(:id).limit(limit)
        when "company"
          Company.active.includes(:tags)
            .where("LOWER(name) LIKE :p", p: pattern)
            .order(:id).limit(limit)
        when "deal"
          Deal.active.includes(:contact, :stage, :tags)
            .where("LOWER(name) LIKE :p", p: pattern)
            .order(:id).limit(limit)
        when "task"
          Task.open.includes(:owner)
            .where("LOWER(title) LIKE :p", p: pattern)
            .order(:id).limit(limit)
        when "activity"
          Activity.includes(:user)
            .where("LOWER(body) LIKE :p", p: pattern)
            .order(:id).limit(limit)
        else
          []
        end
      end

      def clamp_limit(limit)
        value = limit.nil? ? DEFAULT_LIMIT : limit.to_i
        value.clamp(1, MAX_LIMIT)
      end
    end
  end
end
