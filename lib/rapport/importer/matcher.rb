module Rapport
  module Importer
    # Finds the existing record a row is about: by external_id, then, when that
    # is absent or unknown, a contact by email and a company by its website's
    # domain or its name. It never guesses between two records, and one file
    # never writes two of its rows onto one record:
    #
    # - A record an earlier row took is not matched again. A later row with the
    #   same key and the same name is a repeat, reported like a repeated
    #   external_id; with another name (two people on one shared address) it is
    #   a record of its own.
    # - Several records with the key are told apart by name, or the row is an error.
    # - A record whose external_id another row of the file names is that row's.
    class Matcher
      Match = Data.define(:record, :by, :error) do
        def initialize(record: nil, by: nil, error: nil) = super
      end
      # An earlier row of the file: its line, external_id, name and website
      # domain, and the record it took (which has an id only once saved).
      Claim = Data.define(:line, :external_id, :name, :site, :record)

      # rows: the whole file. match_existing: false matches by external_id alone.
      def initialize(mapping, rows: [], match_existing: true)
        @mapping = mapping
        @model = RowBuilder::MODELS.fetch(mapping.record_type)
        @keys = match_existing ? Mapping::MATCH_KEYS.fetch(mapping.record_type) & mapping.match_targets : []
        @external_ids = rows.filter_map { |row| cell(row, "external_id") }.to_set
        @seen = {}
        @claims = Hash.new { |hash, key| hash[key] = [] }
        @taken = Set.new
        reset_cache
      end

      # Forgets the records loaded; which rows came before is kept.
      def reset_cache
        @by_external_id = nil
        @by_key = nil
      end

      # Loads the records a batch of rows may match, so each row is not a query.
      def preload(rows)
        ids = rows.filter_map { |row| cell(row, "external_id") }
        @by_external_id = with_tags(@model.where(external_id: ids)).index_by(&:external_id)
        @by_key = @keys.index_with { |key| records_by(key, rows.filter_map { |row| key_of(row, key) }.uniq) }
      end

      # The Match for a row: a record and what found it, neither when the row
      # is new, or an error.
      def find(row)
        id = cell(row, "external_id")
        if id
          if (line = @seen[id])
            return Match.new(error: "external_id #{id} is already used on line #{line} of this file")
          end

          @seen[id] = row.line
          record = by_external_id(id)
          return Match.new(record: record, by: "external_id") if record
        end

        @keys.each do |key|
          value = key_of(row, key)
          next unless value

          match = find_by_key(row, key, value, id)
          return match if match
        end
        Match.new
      end

      # Marks the record a row took, before it is changed or saved.
      def claim(row, record)
        return if @keys.empty?

        claim = Claim.new(line: row.line, external_id: cell(row, "external_id"), name: name_of(row), site: key_of(row, "website"), record: record)
        @taken << record.id if record.persisted?
        @keys.each do |key|
          value = key_of(row, key)
          @claims[[ key, value ]] << claim if value
        end
      end

      private
        def find_by_key(row, key, value, external_id)
          name = name_of(row)
          earlier = @claims.fetch([ key, value ], [])
          repeat = earlier.find { |claim| repeat?(claim, name, external_id, key_of(row, "website")) }
          return Match.new(error: "#{key} #{cell(row, key)} is already used on line #{repeat.line} of this file") if repeat

          candidates = candidates_for(key, value, earlier)
          candidates = candidates.select(&:active?).presence || candidates
          return candidates.first && Match.new(record: candidates.first, by: key) if candidates.size < 2

          same_name = candidates.select { |record| record_name(record) == name }
          return Match.new(record: same_name.first, by: key) if same_name.one?

          Match.new(error: "#{candidates.size} #{@mapping.record_type.pluralize.downcase} have the #{Mapping::MATCH_LABELS.fetch(key)} #{cell(row, key)}; add an External ID to say which")
        end

        # Two rows that each carry their own external_id, or the same company
        # name on two websites, are two records.
        def repeat?(claim, name, external_id, site)
          return false if claim.name != name
          return false if external_id && claim.external_id

          site.nil? || claim.site.nil? || site == claim.site
        end

        # earlier: the claims on this key, whose records may be too new to be in @taken.
        def candidates_for(key, value, earlier)
          found = @by_key ? @by_key[key][value] : records_by(key, [ value ])[value]
          created = earlier.map { |claim| claim.record.id }
          Array(found).reject { |record| @taken.include?(record.id) || created.include?(record.id) || @external_ids.include?(record.external_id) }
        end

        def by_external_id(id)
          @by_external_id ? @by_external_id[id] : @model.find_by(external_id: id)
        end

        # Records by key: { "jo@x.example" => [contact] }.
        def records_by(key, values)
          return {} if values.empty?

          if key == "email"
            with_tags(@model.where(email: values)).order(:id).group_by { |record| record_key(record, key) }
          else
            ids = company_ids(key).values_at(*values).compact.flatten
            with_tags(@model.where(id: ids)).order(:id).group_by { |record| record_key(record, key) }
          end
        end

        # A domain or a name is compared in Ruby, so every company's is read,
        # once per import: { "example.com" => [ids] }. A row that changes or
        # adds one has taken it, so it need not be read again.
        def company_ids(key)
          @company_ids ||= {}
          @company_ids[key] ||= @model.where.not(key => nil).pluck(:id, key)
            .each_with_object(Hash.new { |h, k| h[k] = [] }) { |(id, value), found| found[normalize(key, value)] << id }
            .tap { |found| found.default_proc = nil }
        end

        def record_key(record, key)
          normalize(key, record.public_send(key))
        end

        def key_of(row, key)
          value = cell(row, key)
          value && normalize(key, value)
        end

        def normalize(key, value)
          case key
          when "email" then @model.email_key(value)
          when "website" then @model.website_key(value)
          else @model.name_key(value)
          end
        end

        def name_of(row)
          parts = @mapping.record_type == "Contact" ? [ cell(row, "first_name"), cell(row, "last_name") ].compact : [ cell(row, "name") ].compact
          parts = [ cell(row, "full_name") ].compact if parts.empty?
          @model.name_key(parts.join(" "))
        end

        def record_name(record)
          @model.name_key(record.respond_to?(:full_name) ? record.full_name : record.name)
        end

        def with_tags(scope)
          @mapping.header_for("tags") ? scope.includes(:tags) : scope
        end

        def cell(row, target)
          header = @mapping.header_for(target)
          header && row[header].presence
        end
    end
  end
end
