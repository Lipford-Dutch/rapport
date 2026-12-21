module Rapport
  module Importer
    # Turns one CSV row into an unsaved record through its model's own setters:
    # one Matcher finds (an update) or a new one (a create). Blank cells leave a
    # field as it is. Problems finding linked records come back as messages;
    # the caller runs the model's validations.
    class RowBuilder
      # record: nil when the row repeats another or could be any of several
      # records. outcome: a DealOutcome to apply once the deal is saved, or nil.
      # matched_by: what found the existing record.
      Built = Data.define(:record, :action, :messages, :outcome, :matched_by)

      MODELS = { "Contact" => Contact, "Company" => Company, "Deal" => Deal }.freeze
      ATTRIBUTES = {
        "Contact" => %w[external_id first_name last_name email phone title notes],
        "Company" => %w[external_id name website phone address notes],
        "Deal" => %w[external_id name expected_close_on]
      }.freeze

      # rows: every row of the file, so a row never takes the record another
      # row names by external_id. move_deals: false leaves an existing deal's
      # pipeline and stage alone.
      def initialize(mapping, rows: [], user: nil, move_deals: true, match_existing: true)
        @mapping = mapping
        @matcher = Matcher.new(mapping, rows: rows, match_existing: match_existing)
        @move_deals = move_deals
        @model = MODELS.fetch(mapping.record_type)
        @user = user
        @custom_fields = @model.active_custom_fields.index_by(&:key)
        reset_cache
      end

      def reset_cache
        @companies = {}
        @matcher.reset_cache
      end

      # Loads the records a batch of rows will update, so each row is not a query.
      def preload(rows)
        @matcher.preload(rows)
      end

      def unchanged?(built)
        record = built.record
        return false if record.new_record?
        return false if built.outcome&.changes?(record)
        return false if record.respond_to?(:company) && record.company&.new_record?
        return false if record.changed?
        return false if record.respond_to?(:tag_list_changed?) && record.tag_list_changed?

        true
      end

      def build(row)
        messages = []
        match = @matcher.find(row)
        return Built.new(record: nil, action: :error, messages: [ match.error ], outcome: nil, matched_by: nil) if match.error

        record = match.record || @model.new
        @matcher.claim(row, record)
        action = record.new_record? ? :create : :update

        assign_core(record, row)
        assign_custom(record, row)
        tags = cell(row, "tags")
        record.tag_list = tags.split(/[;,]/) if tags
        outcome = nil
        case record
        when Contact
          link_contact(record, row, messages)
          link_owner(record, row, messages)
        when Company then link_owner(record, row, messages)
        when Deal
          record.stage_changed_by = @user
          link_deal(record, row, messages)
          outcome = read_outcome(record, row, messages)
        end

        Built.new(record: record, action: action, messages: messages, outcome: outcome, matched_by: match.by)
      end

      def user
        @user
      end

      private
        def cell(row, target)
          header = @mapping.header_for(target)
          header && row[header].presence
        end

        def assign_core(record, row)
          ATTRIBUTES.fetch(@mapping.record_type).each do |attr|
            value = cell(row, attr)
            next unless value
            # A record matched some other way keeps the external_id it has: it
            # is the key some other file knows it by.
            next if attr == "external_id" && record.persisted? && record.external_id.present?

            value = website_value(record, value) if attr == "website"
            value = value[0, 10] if attr == "expected_close_on" && value.match?(/\A\d{4}-\d{2}-\d{2}[T ]/)
            record.public_send(:"#{attr}=", value)
          end
        end

        # A bare domain, as most CRMs export it, becomes an address; a record
        # that already has a fuller address on that domain keeps it.
        BARE_DOMAIN = %r{\A[a-z0-9-]+(?:\.[a-z0-9-]+)+(?:[/?#:]\S*)?\z}i

        def website_value(record, value)
          return value unless BARE_DOMAIN.match?(value)

          key = Company.website_key(value)
          key && Company.website_key(record.website) == key ? record.website : "https://#{value}"
        end

        def assign_custom(record, row)
          values = @custom_fields.each_with_object({}) do |(key, field), found|
            value = cell(row, "custom.#{key}")
            found[key] = canonical_option(field, value) if value
          end
          record.custom_fields = values if values.any?
        end

        # A select value matches its option whatever the case; a multi-select
        # and the other types are read by the model (see HasCustomFields).
        def canonical_option(field, value)
          return value unless field.field_type == "select"

          Array(field.options).find { |o| o.casecmp?(value) } || value
        end

        def link_contact(contact, row, messages)
          full_name = cell(row, "full_name")
          if full_name && cell(row, "first_name").nil?
            first, last = full_name.split(/\s+/, 2)
            contact.first_name = first
            contact.last_name = last if last
          end
          company = find_company(row, messages)
          contact.company = company if company
        end

        def link_deal(deal, row, messages)
          value = cell(row, "value")
          deal.value = value.delete(",").delete_prefix("$") if value
          company = find_company(row, messages)
          deal.company = company if company
          link_deal_contact(deal, row, messages)
          link_deal_stage(deal, row, messages)
          link_deal_owner(deal, row, messages)
        end

        def link_deal_contact(deal, row, messages)
          ext = cell(row, "contact_external_id")
          email = cell(row, "contact_email")
          contact =
            if ext
              Contact.find_by(external_id: ext) || (messages << "no contact has external_id #{ext}" and nil)
            elsif email
              Contact.find_by(email: email.downcase) || (messages << "no contact has email #{email}" and nil)
            end
          deal.contact = contact if contact
          messages << "a deal needs a contact: fill contact_external_id or contact_email" if deal.contact.nil? && !ext && !email
        end

        def link_deal_stage(deal, row, messages)
          return if deal.persisted? && !@move_deals

          pipeline = find_pipeline(row, messages)
          return if pipeline == false

          pipeline ||= deal.pipeline || default_pipeline
          return messages << "there is no pipeline to put the deal in" unless pipeline

          if (given = cell(row, "stage"))
            stage = pipeline.stages.find { |s| s.key.casecmp?(given) || s.name.casecmp?(given) }
            return messages << "stage #{given} is not in the #{pipeline.name} pipeline" unless stage

            deal.stage = stage unless deal.stage_id == stage.id
          elsif deal.stage.nil?
            deal.stage = pipeline.offered_stages.first
          end
          deal.pipeline = pipeline if deal.new_record? || deal.stage&.pipeline_id == pipeline.id
        end

        # The pipeline a row names, nil when it names none, false when it is unknown.
        def find_pipeline(row, messages)
          given = cell(row, "pipeline")
          return nil unless given

          @pipelines ||= Pipeline.ordered.includes(:stages).to_a
          @pipelines.find { |p| p.key.casecmp?(given) || p.name.casecmp?(given) } ||
            (messages << "there is no pipeline #{given}" and false)
        end

        def link_deal_owner(deal, row, messages)
          link_owner(deal, row, messages)
          deal.owner ||= @user
        end

        # A contact or company is left without an owner when the row names none.
        def link_owner(record, row, messages)
          email = cell(row, "owner_email")
          return unless email

          owner = User.find_by(email_address: email.downcase)
          return messages << "no member has email #{email}" unless owner

          record.owner = owner
        end

        def default_pipeline
          @default_pipeline ||= Pipeline.current
        end

        # Like the stage, an existing deal's outcome is left alone when move_deals is false.
        def read_outcome(deal, row, messages)
          return nil if deal.persisted? && !@move_deals

          DealOutcome.read(status: cell(row, "status"), reason: cell(row, "lost_reason"),
            closed_on: cell(row, "closed_on"), deal: deal, messages: messages)
        end

        def find_company(row, messages)
          if (ext = cell(row, "company_external_id"))
            company = Company.find_by(external_id: ext)
            messages << "no company has external_id #{ext}" unless company
            company
          elsif (name = cell(row, "company"))
            @companies[name.downcase] ||= Company.where("lower(name) = ?", name.downcase).order(:archived_at, :id).first ||
              Company.new(name: name)
          end
        end
    end
  end
end
