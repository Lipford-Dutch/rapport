module Rapport
  # Full-text search over contacts, companies, deals, activities and tasks in one SQLite
  # FTS5 table (search_entries) of a title, a body and keys (normalized match
  # keys such as phone digits, see phone_keys). The index is a cache: rebuild!
  # refills it from the records, which stay the truth. User text never reaches
  # MATCH raw.
  module Search
    # Each record's row has a fixed rowid (id * 8 + type code), so keeping it in
    # step is a rowid lookup rather than a scan of the unindexed columns.
    TYPE_CODES = { "Contact" => 1, "Company" => 2, "Deal" => 3, "Activity" => 4, "Task" => 5 }.freeze
    MAX_TOKENS = 12
    MAX_TOKEN_LENGTH = 64
    MARK_START = "\u0002"
    MARK_END = "\u0003"
    # Phone numbers are also indexed as digit runs in the keys column, so a query
    # typed without punctuation finds a formatted number. Shorter runs are left
    # to the ordinary word tokens.
    MIN_PHONE_DIGITS = 4
    NATIONAL_DIGITS = 10
    LOCAL_DIGITS = 7
    PHONE_QUERY = %r{\A[\d\s().+\-/]+\z}

    Result = Data.define(:record_type, :record_id, :title, :summary, :matched_field, :matched_value, :snippet, :archived, :record) do
      def plain_summary
        summary.delete(MARK_START + MARK_END)
      end

      def summary_parts
        split_marked(summary)
      end

      def plain_matched_value
        matched_value&.delete(MARK_START + MARK_END)
      end

      def matched_value_parts
        matched_value ? split_marked(matched_value) : []
      end

      def matched_in
        matched_field ? { field: matched_field, value: plain_matched_value } : nil
      end

      def plain_snippet
        snippet.delete(MARK_START + MARK_END)
      end

      # Splits the snippet into [text, highlighted?] pairs for rendering.
      def snippet_parts
        split_marked(snippet)
      end

      def split_marked(text)
        text.to_s.split(/(#{MARK_START}[^#{MARK_END}]*#{MARK_END})/o).reject(&:empty?).map do |part|
          part.start_with?(MARK_START) ? [ part.delete(MARK_START + MARK_END), true ] : [ part, false ]
        end
      end

      def task_path
        routes = Rails.application.routes.url_helpers
        record.subject ? routes.polymorphic_path(record.subject) : routes.today_path
      end

      def task_fields
        origin = Rails.configuration.x.rapport_url
        { path: task_path, url: ("#{origin}#{task_path}" if origin), due_on: record.due_on.iso8601,
          done: record.done?, subject_name: record.subject&.search_title }.compact
      end

      def to_cli_hash
        subject = record.respond_to?(:subject) ? record.subject : nil
        {
          **(record.is_a?(Task) ? task_fields : Rapport::RecordLink.fields(record_type, record_id, record)),
          record_type: record_type,
          record_id: record_id,
          title: title,
          summary: plain_summary,
          matched_in: matched_in,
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
        records.each do |record|
          remove_rowid(rowid_for(record))
          next unless indexable?(record)

          connection.exec_query(
            "INSERT INTO search_entries (rowid, record_type, record_id, title, body, keys) VALUES (?, ?, ?, ?, ?, ?)",
            "Search Index",
            [ rowid_for(record), record.class.name, record.id, record.search_title.to_s, record.search_body.to_s, record.search_keys.to_s ]
          )
        end
      end
      connection.clear_query_cache
    end

    def remove(record)
      remove_rowid(rowid_for(record))
      connection.clear_query_cache
    end

    def remove_all(record_type, ids)
      list = Array(ids).compact.map(&:to_i).uniq
      return if list.empty?

      code = TYPE_CODES.fetch(record_type.to_s)
      connection.transaction do
        list.each { |id| remove_rowid((id * 8) + code) }
      end
      connection.clear_query_cache
    end

    def remove_rowid(rowid)
      connection.exec_query("DELETE FROM search_entries WHERE rowid = ?", "Search Remove", [ rowid ])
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
        Task.find_in_batches { |batch| index_all(batch) }
        Activity.where(system_entry: false).find_in_batches { |batch| index_all(batch) }
      end
      connection.clear_query_cache
      count
    end

    # Fills an empty index when records exist, such as after a restore.
    def ensure_built!
      rebuild! if count.zero? && (Contact.exists? || Company.exists? || Task.exists?)
    end

    def count
      connection.uncached { connection.select_value("SELECT count(*) FROM search_entries").to_i }
    end

    # The keys column text for phone numbers: each number's digits, plus its
    # last ten and last seven digits when longer, so "5551234567" and "1234567"
    # both find "+1 (555) 123-4567". Separators and a country code never matter.
    def phone_keys(*numbers)
      numbers.flatten.filter_map { |n| n.to_s.unicode_normalize(:nfkc).gsub(/[^0-9]/, "").presence }
        .flat_map { |digits| digit_forms(digits) }
        .uniq
        .join(" ")
    end

    def digit_forms(digits)
      return [] if digits.length < MIN_PHONE_DIGITS

      forms = [ digits ]
      forms << digits[-NATIONAL_DIGITS..] if digits.length > NATIONAL_DIGITS
      forms << digits[-LOCAL_DIGITS..] if digits.length > LOCAL_DIGITS
      forms.map { |d| d[0, MAX_TOKEN_LENGTH] }
    end

    # FTS5 query text built from words only: each token is quoted, so FTS5
    # syntax in user input is matched as text; the last token matches as a prefix.
    # A query that looks like a phone number (digits and phone punctuation
    # only) may also match its run of digits as a prefix, which the keys column
    # holds for every phone number.
    def match_expression(text)
      normalized = text.to_s.unicode_normalize(:nfkc)
      tokens = normalized.scan(/[\p{L}\p{N}]+/)
        .map { |t| t[0, MAX_TOKEN_LENGTH] }
        .first(MAX_TOKENS)
      return nil if tokens.empty?

      quoted = tokens.map { |t| %("#{t}") }
      quoted[-1] = "#{quoted[-1]}*"
      words = quoted.join(" ")

      alternatives = phone_query_digits(normalized).map { |d| %("#{d}"*) } - [ words ]
      return words if alternatives.empty?

      ([ "(#{words})" ] + alternatives).join(" OR ")
    end

    # The digit runs a phone-shaped query should also match: all its digits and,
    # past ten, its last ten (so a typed country code still finds the number).
    def phone_query_digits(normalized)
      return [] unless normalized.strip.match?(PHONE_QUERY)

      digits = normalized.gsub(/[^0-9]/, "")
      return [] if digits.length < MIN_PHONE_DIGITS

      forms = [ digits[0, MAX_TOKEN_LENGTH] ]
      forms << digits[-NATIONAL_DIGITS..] if digits.length > NATIONAL_DIGITS
      forms.uniq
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
        ORDER BY bm25(search_entries, 0.0, 0.0, 10.0, 1.0, 1.0), record_type, CAST(record_id AS INTEGER)
        LIMIT ?
      SQL
      build_results(rows, text)
    end

    def build_results(rows, query_text = "")
      records = load_records(rows)
      rows.filter_map do |type, id, title, raw_snippet|
        record = records.dig(type, id.to_i)
        next unless record
        next if record.is_a?(Task) && record.subject_id && !record.subject

        explanation = Explainer.explain(record, query_text, raw_snippet: raw_snippet)

        Result.new(
          record_type: type,
          record_id: id.to_i,
          title: title,
          summary: explanation.summary,
          matched_field: explanation.matched_field,
          matched_value: explanation.matched_value,
          snippet: explanation.snippet,
          archived: archived?(record),
          record: record
        )
      end
    end

    def load_records(rows)
      rows.group_by(&:first).each_with_object({}) do |(type, group), found|
        model = model_for(type)
        next unless model

        ids = group.map { |row| row[1].to_i }
        scope = model.where(id: ids)
        scope = case type
        when "Contact" then scope.includes(:company, :tags)
        when "Company" then scope.includes(:tags)
        when "Deal" then scope.includes(:contact, :company, :stage, :tags)
        when "Activity", "Task" then scope.includes(:subject)
        else scope
        end
        found[type] = scope.index_by(&:id)
      end
    end

    def model_for(type)
      { "Contact" => Contact, "Company" => Company, "Deal" => Deal, "Activity" => Activity, "Task" => Task }[type]
    end

    def archived?(record)
      target = record.respond_to?(:subject) ? record.subject : record
      target.respond_to?(:archived?) && target.archived?
    end
  end
end
