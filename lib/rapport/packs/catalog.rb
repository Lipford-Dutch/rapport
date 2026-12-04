module Rapport
  module Packs
    # Discovers available packs under packs/ in the application root.
    class Catalog
      def self.packs_root
        Rails.root.join("packs")
      end

      def self.available
        root = packs_root
        return [] unless root.directory?

        root.children.select(&:directory?).sort_by { |p| p.basename.to_s }.filter_map do |dir|
          next unless dir.join("pack.yml").file?

          pack = Loader.load(dir)
          pack if Validator.validate(pack).empty?
        end
      end

      def self.find(name)
        available.find { |pack| pack.name == name.to_s }
      end
    end
  end
end
