require "yaml"

module Rapport
  module Importer
    # Which CSV column fills which field: a core field, custom.<key>, tags,
    # external_id, or a linked record by name, email or external id. Guessed
    # from headers, overridable, and saved as the YAML file `--map` reads:
    #
    #   columns:
    #     First Name: first_name
    #     Region: custom.region
    #     Internal note: skip
    class Mapping
      RECORD_TYPES = %w[Contact Company Deal].freeze
      SKIP = "skip".freeze

      CORE_TARGETS = {
        "Contact" => {
          "external_id" => "External ID", "first_name" => "First name", "last_name" => "Last name",
          "full_name" => "Full name (split into first and last)", "email" => "Email", "phone" => "Phone", "title" => "Title", "notes" => "Notes",
          "company" => "Company (by name)", "company_external_id" => "Company (by external ID)",
          "owner_email" => "Owner (by email)", "tags" => "Tags"
        },
        "Company" => {
          "external_id" => "External ID", "name" => "Name", "website" => "Website", "phone" => "Phone",
          "address" => "Address", "notes" => "Notes", "owner_email" => "Owner (by email)", "tags" => "Tags"
        },
        "Deal" => {
          "external_id" => "External ID", "name" => "Name", "value" => "Value",
          "pipeline" => "Pipeline (key or name)", "stage" => "Stage (key or name)",
          "contact_external_id" => "Contact (by external ID)", "contact_email" => "Contact (by email)",
          "company" => "Company (by name)", "company_external_id" => "Company (by external ID)",
          "owner_email" => "Owner (by email)", "status" => "Status (open, won or lost)",
          "lost_reason" => "Lost reason", "expected_close_on" => "Expected close", "closed_on" => "Closed on", "tags" => "Tags"
        }
      }.freeze

      # What matches a row to an existing record when its external_id does not.
      MATCH_KEYS = { "Contact" => %w[email], "Company" => %w[website name], "Deal" => [] }.freeze
      MATCH_LABELS = { "external_id" => "External ID", "email" => "email", "website" => "website domain", "name" => "name" }.freeze

      # Normalized header => target, for headers that are not a target's own name.
      SYNONYMS = {
        "first" => "first_name", "firstname" => "first_name", "given_name" => "first_name",
        "last" => "last_name", "lastname" => "last_name", "surname" => "last_name", "family_name" => "last_name",
        "e_mail" => "email", "email_address" => "email", "mail" => "email",
        "phone_number" => "phone", "telephone" => "phone", "tel" => "phone", "mobile" => "phone",
        "job_title" => "title", "position" => "title", "note" => "notes", "comments" => "notes",
        "company_name" => "company", "organization" => "company", "organisation" => "company", "account" => "company",
        "externalid" => "external_id", "external_key" => "external_id", "ext_id" => "external_id",
        "url" => "website", "web" => "website", "site" => "website", "tag" => "tags", "labels" => "tags",
        "deal" => "name", "deal_name" => "name", "amount" => "value",
        "owner" => "owner_email", "contact" => "contact_email", "street" => "address", "pipeline_stage" => "stage",
        "stage_key" => "stage", "pipeline_key" => "pipeline", "closed_at" => "closed_on", "closed_date" => "closed_on",
        "outcome" => "status", "reason" => "lost_reason",
        # A CRM's "close date" is the day an open deal should close; a file exported
        # before the column was built in names it as a custom field.
        "close_date" => "expected_close_on", "expected_close_date" => "expected_close_on",
        "expected_closing_date" => "expected_close_on", "custom_expected_close_on" => "expected_close_on",
        "website_url" => "website", "domain" => "website", "company_domain_name" => "website", "domain_name" => "website",
        "e_mail_1_value" => "email", "phone_1_value" => "phone",
        "organization_name" => "company", "organization_title" => "title"
      }.freeze

      attr_reader :record_type, :columns

      def self.targets(record_type)
        custom = CustomField.active_for(record_type).to_h { |f| [ "custom.#{f.key}", f.label ] }
        CORE_TARGETS.fetch(record_type).merge(custom)
      end

      def self.normalize(header)
        header.to_s.strip.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
      end

      def self.guess(record_type, headers)
        targets = targets(record_type)
        by_label = targets.to_h { |target, label| [ normalize(label), target ] }
        taken = []
        columns = headers.to_h do |header|
          target = guess_one(header, targets, by_label, record_type)
          target = nil if taken.include?(target)
          taken << target if target
          [ header, target || SKIP ]
        end
        new(record_type, columns)
      end

      def self.guess_one(header, targets, by_label, record_type)
        raw = header.to_s.strip.downcase
        return raw if targets.key?(raw)

        key = normalize(header)
        return key if targets.key?(key)
        return "custom.#{key}" if targets.key?("custom.#{key}")
        return by_label[key] if by_label.key?(key)

        synonym = SYNONYMS[key]
        synonym = "name" if record_type == "Company" && synonym == "company"
        synonym = "full_name" if record_type == "Contact" && key == "name"
        synonym if targets.key?(synonym)
      end

      # Reads a --map file; headers missing from it are skipped.
      def self.from_yaml(record_type, text, headers)
        data = YAML.safe_load(text.to_s, permitted_classes: [], aliases: false) || {}
        given = data.is_a?(Hash) ? data["columns"] : nil
        raise ArgumentError, "the map file needs a columns: section of header: field lines" unless given.is_a?(Hash)

        columns = headers.to_h { |h| [ h, given.key?(h) ? given[h].to_s.strip : SKIP ] }
        new(record_type, columns, unknown_headers: given.keys.map(&:to_s) - headers)
      rescue Psych::Exception => e
        raise ArgumentError, "the map file is not valid YAML: #{e.message}"
      end

      def initialize(record_type, columns, unknown_headers: [])
        @record_type = RECORD_TYPES.include?(record_type) ? record_type : raise(ArgumentError, "unknown record type: #{record_type}")
        @columns = columns.to_h { |header, target| [ header.to_s, target.to_s.presence || SKIP ] }
        @unknown_headers = unknown_headers
      end

      def target_for(header)
        target = columns[header]
        target == SKIP ? nil : target
      end

      # Header for a target, or nil when no column fills it.
      def header_for(target)
        columns.key(target)
      end

      def external_id_header
        header_for("external_id")
      end

      # What can match a row to an existing record, with the fields mapped here:
      # external_id first, then MATCH_KEYS in order.
      def match_targets
        [ "external_id", *MATCH_KEYS.fetch(record_type) ].select { |target| header_for(target) }
      end

      # "Rows match existing contacts by External ID, then by email; ..."
      def match_summary
        kind = record_type.downcase
        return "No column can match existing #{kind.pluralize}, so every row creates a new #{kind}." if match_targets.empty?

        keys = match_targets.map { |target| MATCH_LABELS.fetch(target) }
        "Rows match existing #{kind.pluralize} by #{keys.join(', then by ')}; a match is updated and the rest are created."
      end

      def errors
        targets = self.class.targets(record_type)
        messages = @unknown_headers.map { |h| "the map names a column the file does not have: #{h}" }
        columns.each do |header, target|
          next if target == SKIP

          messages << "column #{header} maps to #{target}, which is not a #{record_type.downcase} field" unless targets.key?(target)
        end
        columns.values.reject { |t| t == SKIP }.tally.each do |target, n|
          messages << "#{n} columns map to #{target}; map it from one column" if n > 1
        end
        messages
      end

      def valid?
        errors.empty?
      end

      def to_h
        { "record_type" => record_type, "columns" => columns }
      end

      def to_yaml
        { "columns" => columns }.to_yaml
      end
    end
  end
end
