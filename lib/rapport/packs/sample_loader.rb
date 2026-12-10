module Rapport
  module Packs
    # Loads a pack's sample/*.csv through the CSV importer (Rapport::Importer),
    # the one path for CSV in the app. Rows match by external_id alone, never a member's own record that happens to
    # share a name or email, so loading
    # twice makes no duplicates; deals link to contacts and companies by
    # external id. Runs inside the caller's transaction and raises Error on a
    # bad row so the install rolls back.
    class SampleLoader
      class Error < StandardError; end

      ORDER = [ [ "companies.csv", :companies ], [ "contacts.csv", :contacts ], [ "deals.csv", :deals ] ].freeze

      def self.load(pack, owner: nil)
        new(pack, owner: owner).load
      end

      def initialize(pack, owner: nil)
        @pack = pack
        @owner = owner || Current.user || User.order(:id).first
      end

      # Counts of rows created or updated per file.
      def load
        counts = { companies: 0, contacts: 0, deals: 0 }
        return counts unless @pack.samples.is_a?(Hash)

        ORDER.each do |filename, key|
          entry = @pack.samples[filename]
          next unless entry
          # A deal needs an owner; say so rather than leave the deals out without a word.
          raise Error, "#{entry['file']}: sample deals need a member to own them; add one (bin/rapport user add) and install with --sample again" if key == :deals && @owner.nil?

          counts[key] = load_file(entry, Schema::SAMPLE_FILE_MAP.fetch(filename))
        end
        counts
      end

      private
        def load_file(entry, record_type)
          csv = entry["csv"] || Rapport::Importer::CsvFile.read(File.join(@pack.dir.to_s, entry["file"]))
          mapping = Rapport::Importer::Mapping.guess(record_type, csv.headers)
          # A custom column whose field is retired (or not installed) is skipped, as a form would.
          unmapped = csv.headers.reject { |h| mapping.target_for(h) || h.start_with?("custom.") }
          raise Error, "#{entry['file']}: no #{record_type.downcase} field for column #{unmapped.join(', ')}" if unmapped.any?

          report = Rapport::Importer::Runner.new(csv, mapping, user: @owner, move_deals: false, match_existing: false).call
          raise Error, "#{entry['file']}: #{report.error_lines.join('; ')}" unless report.ok?

          report.created + report.updated
        end
    end
  end
end
