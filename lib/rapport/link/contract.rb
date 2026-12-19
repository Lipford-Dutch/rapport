require "json"
require "json_schemer"

module Rapport
  module Link
    # The Link v1 JSON Schemas (lib/rapport/link/schemas, copied unchanged from
    # the link-protocol repository at the commit in PINNED). Every document
    # Rapport receives is checked before it is used, and every one it sends is
    # checked in the tests.
    module Contract
      DIR = File.expand_path("schemas", __dir__)
      ID_BASE = "https://raw.githubusercontent.com/Lipford-Dutch/link-protocol/main/schemas/".freeze
      NAMES = %w[
        connection discovery error event-envelope events-page pair-request pair-response
        previews-request previews-response rapport-cairn-events rapport-cairn-project-create-request
        rapport-cairn-project-create-response rapport-timeline-entry
      ].freeze

      module_function

      def pinned_commit
        File.read(File.join(DIR, "PINNED")).strip
      end

      def schemer(name)
        raise ArgumentError, "unknown Link v1 schema #{name}" unless NAMES.include?(name.to_s)

        @schemers ||= {}
        @schemers[name.to_s] ||= JSONSchemer.schema(
          read(name),
          ref_resolver: method(:resolve),
          format: true,
          regexp_resolver: "ecma"
        )
      end

      # Error messages for document against the named schema (empty when it
      # conforms), plus the cross-field rules the schemas cannot express.
      def errors(name, document)
        list = schemer(name).validate(document).map { |e| "#{e['data_pointer'].presence || '#'}: #{e['type']}" }.first(5)
        list + semantic_errors(document)
      end

      def valid?(name, document)
        errors(name, document).empty?
      end

      def semantic_errors(document)
        found = []
        visit = lambda do |node, where|
          case node
          when Hash
            if node.keys.sort == %w[done total] && node.values.all?(Integer) && node["done"] > node["total"]
              found << "#{where}: progress done exceeds total"
            end
            node.each { |k, v| visit.call(v, "#{where}/#{k}") }
          when Array
            node.each_with_index { |v, i| visit.call(v, "#{where}/#{i}") }
          end
        end
        visit.call(document, "#")

        if document.is_a?(Hash) && document["previews"].is_a?(Array)
          document["previews"].each_with_index do |item, i|
            next unless item.is_a?(Hash) && item["preview"].is_a?(Hash)

            ref, preview = item["ref"] || {}, item["preview"]
            if ref.key?("type") && [ ref["type"], ref["id"] ] != [ preview["type"], preview["id"] ]
              found << "#/previews/#{i}: preview type/id does not match the ref"
            end
            found << "#/previews/#{i}: preview url does not match the ref url" if ref.key?("url") && ref["url"] != preview["url"]
          end
        end
        found
      end

      def read(name)
        JSON.parse(File.read(File.join(DIR, "#{name}.schema.json")))
      end

      def resolve(uri)
        file = uri.to_s.split("#").first.to_s.delete_prefix(ID_BASE).delete_suffix(".schema.json")
        raise ArgumentError, "unknown schema reference #{uri}" unless NAMES.include?(file) || file == "common"

        read(file)
      end
    end
  end
end
