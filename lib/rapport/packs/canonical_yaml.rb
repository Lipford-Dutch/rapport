require "yaml"

module Rapport
  module Packs
    # Serializes pack data into one deterministic YAML form so install -> export
    # round-trips byte for byte.
    module CanonicalYaml
      def self.dump(data)
        YAML.dump(data, line_width: -1).gsub(/[ \t]+$/, "")
      end
    end
  end
end
