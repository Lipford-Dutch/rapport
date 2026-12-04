module Rapport
  # Full-text search over contacts, companies, deals and activities in one SQLite
  # FTS5 table (search_entries). The index is a cache: rebuild! refills it from
  # the records, which stay the truth. User text never reaches MATCH raw.
  module Search
    # Each record's row has a fixed rowid (id * 8 + type code), so keeping it in
    # step is a rowid lookup rather than a scan of the unindexed columns.
    TYPE_CODES = { "Contact" => 1, "Company" => 2, "Deal" => 3, "Activity" => 4 }.freeze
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
      return if deferred?

      index_all([ record ])
    end

    # Writes the rows for many records at once (an import indexes each batch so).
    def index_all(records)
      connection.transaction do
        records.each_slice(200) do |slice|
          remove_rowids(slice.map { |r| rowid_for(r) })
          rows = slice.select { |r| indexable?(r) }
          next if rows.empty?

          placeholders = Array.new(rows.size, "(?, ?, ?, ?, ?)").join(", ")
          binds = rows.flat_map { |r| [ rowid_for(r), r.class.name, r.id, r.search_title.to_s, r.search_body.to_s ] }
          connection.exec_query(
            "INSERT INTO search_entries (rowid, record_type, record_id, title, body) VALUES #{placeholders}",
            "Search Index", binds
          )
        end
      end
      connection.clear_query_cache
    end

    def remove(record)
      remove_rowids([ rowid_for(record) ])
      connection.clear_query_cache
    end

    def remove_rowids(rowids)
      placeholders = Array.new(rowids.size, "?").join(", ")
      connection.exec_query("DELETE FROM search_entries WHERE rowid IN (#{placeholders})", "Search Remove", rowids)
    end

    # Skips per-record indexing inside the block; the caller indexes in bulk.
    def deferring
      previous = Thread.current[:rapport_search_deferred]
      Thread.current[:rapport_search_deferred] = true
      yield
    ensure
      Thread.current[:rapport_search_deferred] = previous
    end

    def deferred?
      Thread.current[:rapport_search_deferred] == true
    end

    def rowid_for(record)
      (record.id * 8) + TYPE_CODES.fetch(record.class.name)
    end

    def indexable?(record)
      record.persisted? && record.searchable?
    end

    # Empties the index and refills it from every record.
    def rebuild!
      connection.transaction do
        connection.exec_query("DELETE FROM search_entries", "Search Clear")
        Contact.includes(:company, :tags).find_in_batches { |batch| index_all(batch) }
        Company.includes(:tags).find_in_batches { |batch| index_all(batch) }
        Deal.includes(:contact, :company, :stage, :tags).find_in_batches { |batch| index_all(batch) }
        Activity.where(system_entry: false).find_in_batches { |batch| index_all(batch) }
      end
      connection.clear_query_cache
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
