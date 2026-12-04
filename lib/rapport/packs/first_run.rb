module Rapport
  module Packs
    # The pack chosen at first-run setup: installed with its first pipeline as
    # the primary one. When that pack ships its own pipeline, the pipelines
    # already there (the general pack's, from bin/setup) that hold no deals are
    # archived, so the new owner sees only the pipeline they chose.
    module FirstRun
      module_function

      def install(pack, sample: false, owner: nil)
        result = Installer.install(pack.dir, sample: sample, owner: owner, primary: true)
        return result unless result.success?

        own_keys = Array(pack.pipelines).filter_map { |p| p["key"] if p.is_a?(Hash) }
        archive_unused_except(own_keys) if own_keys.any?
        result
      end

      def archive_unused_except(keys)
        Pipeline.active.where.not(key: keys).find_each do |pipeline|
          pipeline.archive! unless pipeline.deals.exists?
        end
      end
    end
  end
end
