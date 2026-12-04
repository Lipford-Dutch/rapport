module Rapport
  # Full-text search over contacts, companies, deals and activities in one SQLite
  # FTS5 table (search_entries). The index is a cache: rebuild! refills it from
  # the records, which stay the truth. User text never reaches MATCH raw.
  module Search
    MAX_TOKENS = 12
    MAX_TOKEN_LENGTH = 64
    MARK_START = "\u0002"
    MARK_END = "\u0003"

    Result = Data.define(:record_type, :record_id, :title, :snippet, :archived, :record) do
      def plain_snippet
        snippet.delete(MARK_START + MARK_END)
      end

      # Splits the snippet into [text, highlighted?] pairs for rendering.
      def snippet_parts
        snippet.split(/(#{MARK_START}[^#{MARK_END}]*#{MARK_END})/o).reject(&:empty?).map do |part|
          part.start_with?(MARK_START) ? [ part.delete(MARK_START + MARK_END), true ] : [ part, false ]
        end
      end

      def to_cli_hash
        subject = record.is_a?(Activity) ? record.subject : nil
        {
          record_type: record_type,
          record_id: record_id,
          title: title,
          snippet: plain_snippet,
          archived: archived,
          subject_type: subject&.class&.name,
          subject_id: subject&.id
        }
      end
    end

    module_function

    def connection
      ActiveRecord::Base.connection
    end

    def index(record)
      return remove(record) unless indexable?(record)

      connection.transaction do
        remove(record)
        connection.insert(
          "INSERT INTO search_entries (record_type, record_id, title, body) VALUES (?, ?, ?, ?)",
          "Search Index", nil, nil, nil,
          [ record.class.name, record.id, record.search_title.to_s, record.search_body.to_s ]
        )
      end
    end

    def remove(record)
      connection.delete(
        "DELETE FROM search_entries WHERE record_type = ? AND record_id = ?",
        "Search Remove",
        [ record.class.name, record.id ]
      )
    end

    def indexable?(record)
      record.persisted? && record.searchable?
    end

    # Empties the index and refills it from every record.
    def rebuild!
      connection.transaction do
        connection.delete("DELETE FROM search_entries", "Search Clear")
        Contact.includes(:company, :tags).find_each { |r| index(r) }
        Company.includes(:tags).find_each { |r| index(r) }
        Deal.includes(:contact, :company, :stage, :tags).find_each { |r| index(r) }
        Activity.where(system_entry: false).find_each { |r| index(r) }
      end
      count
    end

    # Fills an empty index when records exist, such as after a restore.
    def ensure_built!
      rebuild! if count.zero? && (Contact.exists? || Company.exists?)
    end

    def count
      connection.uncached { connection.select_value("SELECT count(*) FROM search_entries").to_i }
    end

    # FTS5 query text built from words only: each token is quoted, so FTS5
    # syntax in user input is matched as text; the last token matches as a prefix.
    def match_expression(text)
      tokens = text.to_s.unicode_normalize(:nfkc).scan(/[\p{L}\p{N}]+/)
        .map { |t| t[0, MAX_TOKEN_LENGTH] }
        .first(MAX_TOKENS)
      return nil if tokens.empty?

      quoted = tokens.map { |t| %("#{t}") }
      quoted[-1] = "#{quoted[-1]}*"
      quoted.join(" ")
    end

    # Ranked results (title weighted over body) with a highlighted snippet.
    def query(text, limit: 50)
      expression = match_expression(text)
      return [] unless expression

      rows = connection.uncached { connection.select_rows(<<~SQL.squish, "Search Query", [ expression, limit.to_i ]) }
        SELECT record_type, record_id, title,
          snippet(search_entries, -1, char(2), char(3), '…', 16)
        FROM search_entries
        WHERE search_entries MATCH ?
        ORDER BY bm25(search_entries, 0.0, 0.0, 10.0, 1.0), record_type, CAST(record_id AS INTEGER)
        LIMIT ?
      SQL
      build_results(rows)
    end

    def build_results(rows)
      records = load_records(rows)
      rows.filter_map do |type, id, title, snippet|
        record = records.dig(type, id.to_i)
        next unless record

        Result.new(
          record_type: type, record_id: id.to_i, title: title, snippet: snippet.to_s,
          archived: archived?(record), record: record
        )
      end
    end

    def load_records(rows)
      rows.group_by(&:first).each_with_object({}) do |(type, group), found|
        model = model_for(type)
        next unless model

        ids = group.map { |row| row[1].to_i }
        scope = model.where(id: ids)
        scope = scope.includes(:subject) if type == "Activity"
        found[type] = scope.index_by(&:id)
      end
    end

    def model_for(type)
      { "Contact" => Contact, "Company" => Company, "Deal" => Deal, "Activity" => Activity }[type]
    end

    def archived?(record)
      target = record.is_a?(Activity) ? record.subject : record
      target.respond_to?(:archived?) && target.archived?
    end
  end
end
