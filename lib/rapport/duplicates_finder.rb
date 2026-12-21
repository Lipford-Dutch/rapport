module Rapport
  # Finds likely duplicate pairs of active contacts or companies, strongest
  # matches first, using SQL grouping so large lists (50,000+ records) stay fast.
  # Archived records and pairs marked "Not duplicates" are left out.
  class DuplicatesFinder
    PER_PAGE = 25
    MAX_GROUPS_PER_RULE = 250
    MAX_GROUP_SIZE = 20
    MAX_PAIRS = 500

    CONTACT_PHONE_SQL = <<~SQL.squish.freeze
      WITH keyed AS (
        SELECT id, phone, #{DuplicateDetectable::PHONE_KEY_SQL} AS k
        FROM contacts
        WHERE archived_at IS NULL
          AND phone IS NOT NULL
          AND LENGTH(#{DuplicateDetectable::STRIPPED_PHONE_SQL}) >= #{DuplicateDetectable::MIN_PHONE_DIGITS}
      ),
      dup_groups AS (
        SELECT k FROM keyed GROUP BY k HAVING COUNT(*) > 1 ORDER BY k LIMIT ?
      )
      SELECT keyed.k, keyed.id, keyed.phone
      FROM keyed INNER JOIN dup_groups d ON keyed.k = d.k
      ORDER BY keyed.k, keyed.id
    SQL

    COMPANY_PHONE_SQL = <<~SQL.squish.freeze
      WITH keyed AS (
        SELECT id, phone, #{DuplicateDetectable::PHONE_KEY_SQL} AS k
        FROM companies
        WHERE archived_at IS NULL
          AND phone IS NOT NULL
          AND LENGTH(#{DuplicateDetectable::STRIPPED_PHONE_SQL}) >= #{DuplicateDetectable::MIN_PHONE_DIGITS}
      ),
      dup_groups AS (
        SELECT k FROM keyed GROUP BY k HAVING COUNT(*) > 1 ORDER BY k LIMIT ?
      )
      SELECT keyed.k, keyed.id, keyed.phone
      FROM keyed INNER JOIN dup_groups d ON keyed.k = d.k
      ORDER BY keyed.k, keyed.id
    SQL

    Pair = Data.define(:first, :second, :reasons)

    def self.find(record_type, page: 1, per_page: PER_PAGE)
      new(record_type).paginate(page: page, per_page: per_page)
    end

    def initialize(record_type)
      @record_type = normalize_record_type(record_type)
    end

    def paginate(page: 1, per_page: PER_PAGE)
      entries = collect_pairs
      total = entries.size
      total_pages = [ (total.to_f / per_page).ceil, 1 ].max
      number = page.to_i
      number = 1 if number < 1
      number = total_pages if number > total_pages

      slice = entries.slice((number - 1) * per_page, per_page) || []
      hydrated = hydrate(slice)

      Page.new(records: hydrated, number: number, per_page: per_page, total_count: total)
    end

    private
      def normalize_record_type(type)
        case type.to_s.downcase
        when "contact", "contacts" then "Contact"
        when "company", "companies" then "Company"
        else raise ArgumentError, "unsupported duplicate record_type: #{type.inspect}"
        end
      end

      def connection
        ActiveRecord::Base.connection
      end

      def collect_pairs
        dismissed = DismissedDuplicate.dismissed_pairs_for(@record_type)
        pairs = []
        pairs_by_key = {}

        rules.each_with_index do |(label, groups), rank|
          groups.each do |ids|
            ids.uniq.sort.first(MAX_GROUP_SIZE).combination(2) do |first_id, second_id|
              key = [ first_id, second_id ]
              next if dismissed.include?(key)

              if (existing = pairs_by_key[key])
                existing[:reasons] << label unless existing[:reasons].include?(label)
              elsif pairs.size < MAX_PAIRS
                entry = { first_id: first_id, second_id: second_id, rank: rank, reasons: [ label ] }
                pairs_by_key[key] = entry
                pairs << entry
              end
            end
          end
        end

        pairs
      end

      def rules
        if @record_type == "Contact"
          [
            [ "Same email", contact_email_groups ],
            [ "Same phone", phone_groups(Contact) ],
            [ "Same name and company", contact_name_company_groups ]
          ]
        else
          [
            [ "Same website", company_website_groups ],
            [ "Same phone", phone_groups(Company) ],
            [ "Same name", company_name_groups ]
          ]
        end
      end

      def contact_email_groups
        rows = connection.select_rows(<<~SQL.squish, "Duplicates Contact Email", [ MAX_GROUPS_PER_RULE ])
          WITH dup_groups AS (
            SELECT LOWER(TRIM(email)) AS k
            FROM contacts
            WHERE archived_at IS NULL AND email IS NOT NULL AND TRIM(email) != ''
            GROUP BY k
            HAVING COUNT(*) > 1
            ORDER BY k
            LIMIT ?
          )
          SELECT LOWER(TRIM(c.email)) AS k, c.id
          FROM contacts c
          INNER JOIN dup_groups d ON LOWER(TRIM(c.email)) = d.k
          WHERE c.archived_at IS NULL
          ORDER BY d.k, c.id
        SQL
        group_rows(rows)
      end

      def phone_groups(model)
        sql = model == Contact ? CONTACT_PHONE_SQL : COMPANY_PHONE_SQL
        rows = connection.select_rows(sql, "Duplicates #{model.name} Phone", [ MAX_GROUPS_PER_RULE ])

        grouped = Hash.new { |h, k| h[k] = [] }
        rows.each do |_sql_k, id, phone|
          key = model.phone_key(phone)
          grouped[key] << id.to_i if key
        end
        grouped.values.select { |ids| ids.size > 1 }
      end

      def contact_name_company_groups
        name_expr = "LOWER(TRIM(first_name || CASE WHEN last_name IS NOT NULL AND TRIM(last_name) != '' THEN ' ' || TRIM(last_name) ELSE '' END))"
        rows = connection.select_rows(<<~SQL.squish, "Duplicates Contact Name Company", [ MAX_GROUPS_PER_RULE ])
          WITH keyed AS (
            SELECT id, company_id, #{name_expr} AS full_key
            FROM contacts
            WHERE archived_at IS NULL AND company_id IS NOT NULL
          ),
          dup_groups AS (
            SELECT company_id, full_key
            FROM keyed
            GROUP BY company_id, full_key
            HAVING COUNT(*) > 1
            ORDER BY company_id, full_key
            LIMIT ?
          )
          SELECT keyed.company_id || '|' || keyed.full_key AS k, keyed.id
          FROM keyed
          INNER JOIN dup_groups d ON keyed.company_id = d.company_id AND keyed.full_key = d.full_key
          ORDER BY keyed.company_id, keyed.full_key, keyed.id
        SQL
        group_rows(rows)
      end

      def company_website_groups
        rows = connection.select_rows(<<~SQL.squish, "Duplicates Company Website", [ MAX_GROUPS_PER_RULE ])
          WITH normalized AS (
            SELECT id, website,
                   LOWER(TRIM(
                     CASE
                       WHEN LOWER(TRIM(website)) LIKE 'https://%' THEN SUBSTR(TRIM(website), 9)
                       WHEN LOWER(TRIM(website)) LIKE 'http://%' THEN SUBSTR(TRIM(website), 8)
                       ELSE TRIM(website)
                     END
                   )) AS no_scheme
            FROM companies
            WHERE archived_at IS NULL AND website IS NOT NULL AND TRIM(website) != ''
          ),
          hosts AS (
            SELECT id, website,
                   CASE WHEN INSTR(no_scheme, '/') > 0 THEN SUBSTR(no_scheme, 1, INSTR(no_scheme, '/') - 1) ELSE no_scheme END AS hp
            FROM normalized
          ),
          clean AS (
            SELECT id, website,
                   CASE
                     WHEN hp LIKE 'www.%' THEN SUBSTR(hp, 5)
                     WHEN hp LIKE 'm.%' THEN SUBSTR(hp, 3)
                     ELSE hp
                   END AS hmp
            FROM hosts
          ),
          final_hosts AS (
            SELECT id, website,
                   CASE WHEN INSTR(hmp, ':') > 0 THEN SUBSTR(hmp, 1, INSTR(hmp, ':') - 1) ELSE hmp END AS host
            FROM clean
          ),
          dup_groups AS (
            SELECT host
            FROM final_hosts
            WHERE INSTR(host, '.') > 0
            GROUP BY host
            HAVING COUNT(*) > 1
            ORDER BY host
            LIMIT ?
          )
          SELECT f.id, f.website
          FROM final_hosts f
          INNER JOIN dup_groups d ON f.host = d.host
          ORDER BY f.host, f.id
        SQL

        grouped = Hash.new { |h, k| h[k] = [] }
        rows.each do |id, website|
          host = Company.website_key(website)
          grouped[host] << id.to_i if host
        end
        grouped.values.select { |ids| ids.size > 1 }
      end

      def company_name_groups
        cleaned = "TRIM(LOWER(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(" \
                  "REPLACE(name, '.', ''), '''', ''), ',', ' '), '-', ' '), '&', ' '), '/', ' '), '(', ' '), ')', ' '), '\"', ' ')))"
        first_word = "CASE WHEN INSTR(#{cleaned}, ' ') > 0 THEN SUBSTR(#{cleaned}, 1, INSTR(#{cleaned}, ' ') - 1) ELSE #{cleaned} END"
        rows = connection.select_rows(<<~SQL.squish, "Duplicates Company Name", [ MAX_GROUPS_PER_RULE * 2 ])
          WITH keyed AS (
            SELECT id, name, #{first_word} AS bucket
            FROM companies
            WHERE archived_at IS NULL AND name IS NOT NULL AND TRIM(name) != ''
          ),
          dup_buckets AS (
            SELECT bucket
            FROM keyed
            WHERE bucket != ''
            GROUP BY bucket
            HAVING COUNT(*) > 1
            ORDER BY bucket
            LIMIT ?
          )
          SELECT keyed.id, keyed.name
          FROM keyed
          INNER JOIN dup_buckets d ON keyed.bucket = d.bucket
          ORDER BY keyed.bucket, keyed.id
        SQL

        grouped = Hash.new { |h, k| h[k] = [] }
        rows.each do |id, name|
          key = Company.company_duplicate_name_key(name)
          grouped[key] << id.to_i if key
        end
        grouped.values.select { |ids| ids.size > 1 }
      end

      def group_rows(rows)
        grouped = Hash.new { |h, k| h[k] = [] }
        rows.each { |key, id| grouped[key] << id.to_i }
        grouped.values.select { |ids| ids.size > 1 }
      end

      def hydrate(entries)
        ids = entries.flat_map { |e| [ e[:first_id], e[:second_id] ] }.uniq
        return [] if ids.empty?

        records =
          if @record_type == "Contact"
            Contact.where(id: ids).includes(:company, avatar_attachment: :blob).index_by(&:id)
          else
            Company.where(id: ids).includes(logo_attachment: :blob).index_by(&:id)
          end

        entries.filter_map do |e|
          first = records[e[:first_id]]
          second = records[e[:second_id]]
          next unless first && second

          Pair.new(first: first, second: second, reasons: e[:reasons])
        end
      end
  end
end
