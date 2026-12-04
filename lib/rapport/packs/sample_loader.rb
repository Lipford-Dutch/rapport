module Rapport
  module Packs
    # Minimal CSV sample loader behind one entry point (SampleLoader.load) so M5/M6
    # can swap it for the shared CSV importer later. Matches by external_id so
    # loading sample data twice creates no duplicates.
    class SampleLoader
      def self.load(pack, owner: nil)
        new(pack, owner: owner).load
      end

      def initialize(pack, owner: nil)
        @pack = pack
        @owner = owner || Current.user || User.order(:id).first
      end

      def load
        return { companies: 0, contacts: 0, deals: 0 } unless @pack.samples.is_a?(Hash)

        counts = { companies: 0, contacts: 0, deals: 0 }
        counts[:companies] = load_companies(@pack.samples["companies.csv"])
        counts[:contacts] = load_contacts(@pack.samples["contacts.csv"])
        counts[:deals] = load_deals(@pack.samples["deals.csv"]) if @owner
        counts
      end

      private
        def load_companies(entry)
          return 0 unless entry

          count = 0
          Array(entry["rows"]).each do |row|
            ext = row["external_id"].to_s.strip
            next if ext.empty?

            company = Company.find_or_initialize_by(external_id: ext)
            company.name = row["name"].to_s.strip if row["name"].present?
            company.website = row["website"] if row.key?("website")
            company.phone = row["phone"] if row.key?("phone")
            company.address = row["address"] if row.key?("address")
            company.notes = row["notes"] if row.key?("notes")
            apply_extras(company, row)

            if company.new_record? || company.changed? || row["tags"].present?
              company.save!
              count += 1
            end
          end
          count
        end

        def load_contacts(entry)
          return 0 unless entry

          count = 0
          Array(entry["rows"]).each do |row|
            ext = row["external_id"].to_s.strip
            next if ext.empty?

            contact = Contact.find_or_initialize_by(external_id: ext)
            contact.first_name = row["first_name"].to_s.strip if row["first_name"].present?
            contact.last_name = row["last_name"] if row.key?("last_name")
            contact.email = row["email"] if row.key?("email")
            contact.phone = row["phone"] if row.key?("phone")
            contact.title = row["title"] if row.key?("title")
            contact.notes = row["notes"] if row.key?("notes")
            if row["company_external_id"].present?
              contact.company = Company.find_by(external_id: row["company_external_id"].strip)
            end
            apply_extras(contact, row)

            if contact.new_record? || contact.changed? || row["tags"].present?
              contact.save!
              count += 1
            end
          end
          count
        end

        def load_deals(entry)
          return 0 unless entry

          count = 0
          Array(entry["rows"]).each do |row|
            ext = row["external_id"].to_s.strip
            next if ext.empty?

            contact = Contact.find_by(external_id: row["contact_external_id"].to_s.strip)
            next unless contact

            pipeline = Pipeline.find_by(key: row["pipeline_key"].to_s.strip) || Pipeline.current
            stage = pipeline.stages.find_by(key: row["stage_key"].to_s.strip) || pipeline.stages.first
            next unless stage

            deal = Deal.find_or_initialize_by(external_id: ext)
            deal.name = row["name"].to_s.strip if row["name"].present?
            deal.contact = contact
            deal.company = Company.find_by(external_id: row["company_external_id"].to_s.strip) || contact.company
            deal.owner ||= @owner
            deal.pipeline = pipeline
            deal.stage = stage if deal.new_record?
            deal.value = row["value"] if row["value"].present?
            apply_extras(deal, row)

            if deal.new_record? || deal.changed? || row["tags"].present?
              deal.save!
              count += 1
            end
          end
          count
        end

        def apply_extras(record, row)
          custom = {}
          row.each do |k, v|
            next unless k.to_s.start_with?("custom.")

            custom[k.to_s.delete_prefix("custom.")] = v
          end
          record.custom_fields = custom if custom.any?
          record.tag_list = row["tags"] if row["tags"].present?
        end
    end
  end
end
