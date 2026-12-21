require "yaml"

module Rapport
  module Packs
    # Reads a pack folder into a Pack value object without touching the database.
    # Rejects symlinks, path escapes, oversized files, non-UTF-8 files, deeply
    # nested YAML and unsafe YAML constructs; strips UTF-8 BOMs.
    class Loader
      BOM = "\xEF\xBB\xBF".b
      MAX_YAML_DEPTH = 12

      class DepthGuard < Psych::Handler
        class TooDeep < StandardError; end

        def initialize(max_depth)
          @max_depth = max_depth
          @depth = 0
        end

        def start_mapping(*); enter; end
        def start_sequence(*); enter; end
        def end_mapping; @depth -= 1; end
        def end_sequence; @depth -= 1; end

        private
          def enter
            @depth += 1
            raise TooDeep if @depth > @max_depth
          end
      end

      def self.load(dir)
        new(dir).load
      end

      def initialize(dir)
        @dir = dir.to_s
        @errors = []
      end

      def load
        unless File.directory?(@dir)
          return empty_pack([ "pack directory does not exist: #{@dir}" ])
        end

        @root = File.realpath(@dir)
        check_directory_tree!

        meta = read_yaml("pack.yml", required: true)
        pipelines = read_yaml("pipelines.yml", required: false)
        fields = read_yaml("fields.yml", required: false)
        views = read_yaml("views.yml", required: false)
        templates = read_templates
        schedules = read_yaml("schedules.yml", required: false)
        samples = read_samples
        use_core_expected_close(fields, views)

        Pack.new(
          dir: @root,
          meta: meta,
          pipelines: pipelines,
          fields: fields,
          views: views,
          templates: templates,
          schedules: schedules,
          samples: samples,
          load_errors: @errors.freeze
        )
      end

      private
        def empty_pack(errors)
          Pack.new(
            dir: @dir, meta: nil, pipelines: nil, fields: nil,
            views: nil, templates: [], schedules: nil, samples: {}, load_errors: errors.freeze
          )
        end

        # A deal's expected close was a custom field of the general pack before
        # it was built in. A pack exported then still carries it: read its date
        # field as the built-in one, so installing it does not bring back a twin.
        def use_core_expected_close(fields, views)
          list = fields["deal"] if fields.is_a?(Hash)
          return unless list.is_a?(Array)

          old = list.find { |f| f.is_a?(Hash) && f["key"] == "expected_close_on" && f["type"] == "date" }
          return unless old

          list.delete(old)
          swap = ->(name) { %w[custom.expected_close_on custom:expected_close_on].include?(name) ? "expected_close_on" : name }
          Array((views["deal"] if views.is_a?(Hash))).grep(Hash).each do |view|
            Array(view["filters"]).grep(Hash).each { |f| f["field"] = swap.(f["field"]) if f.key?("field") }
            view["columns"] = view["columns"].map(&swap) if view["columns"].is_a?(Array)
            view["sort"]["field"] = swap.(view["sort"]["field"]) if view["sort"].is_a?(Hash) && view["sort"].key?("field")
            view["group_by"] = swap.(view["group_by"]) if view.key?("group_by")
          end
        end

        def check_directory_tree!
          count = 0
          Dir.glob(File.join(@root, "**", "*"), File::FNM_DOTMATCH).sort.each do |entry|
            base = File.basename(entry)
            next if base.start_with?(".")

            rel = entry.delete_prefix("#{@root}/")
            if File.symlink?(entry)
              @errors << "#{rel}: symlinks are not allowed inside a pack"
              next
            end

            resolved = File.realpath(entry)
            unless resolved == @root || resolved.start_with?("#{@root}/")
              @errors << "#{rel}: path escapes the pack directory"
              next
            end

            if File.file?(entry)
              count += 1
              if File.size(entry) > Schema::MAX_FILE_BYTES
                @errors << "#{rel}: exceeds maximum size of #{Schema::MAX_FILE_BYTES} bytes"
              end
            end
          end

          if count > Schema::MAX_FILES
            @errors << "pack.yml: pack contains #{count} files (maximum is #{Schema::MAX_FILES})"
          end
        end

        def safe_file_path(rel)
          path = File.join(@root, rel)
          return nil unless File.exist?(path) || File.symlink?(path)
          return nil if File.symlink?(path)

          resolved = File.realpath(path)
          return nil unless resolved.start_with?("#{@root}/")
          return nil unless File.file?(resolved)
          return nil if File.size(resolved) > Schema::MAX_FILE_BYTES

          resolved
        end

        def read_utf8(rel, path)
          bytes = File.binread(path)
          bytes = bytes.byteslice(BOM.bytesize..) if bytes.start_with?(BOM)
          text = bytes.force_encoding(Encoding::UTF_8)
          unless text.valid_encoding?
            @errors << "#{rel}: invalid UTF-8"
            return nil
          end
          if text.include?("\u0000")
            @errors << "#{rel}: contains null bytes"
            return nil
          end

          text
        end

        def safe_load_yaml(rel, content, label: "YAML")
          Psych::Parser.new(DepthGuard.new(MAX_YAML_DEPTH)).parse(content)
          YAML.safe_load(content, permitted_classes: [], permitted_symbols: [], aliases: false)
        rescue DepthGuard::TooDeep
          @errors << "#{rel}: #{label} is nested deeper than #{MAX_YAML_DEPTH} levels"
          nil
        rescue Psych::DisallowedClass, Psych::AliasesNotEnabled, Psych::SyntaxError, SystemStackError => e
          @errors << "#{rel}: invalid #{label} (#{e.message})"
          nil
        end

        def read_yaml(rel, required:)
          path = safe_file_path(rel)
          unless path
            if required && !File.symlink?(File.join(@root, rel))
              @errors << "#{rel}: file is required"
            end
            return nil
          end

          content = read_utf8(rel, path)
          return nil unless content

          safe_load_yaml(rel, content)
        end

        def read_templates
          dir = File.join(@root, "templates")
          return [] unless File.directory?(dir) && !File.symlink?(dir)

          entries = []
          Dir.children(dir).sort.each do |filename|
            next if filename.start_with?(".")

            rel = "templates/#{filename}"
            path = safe_file_path(rel)
            next unless path

            unless filename.end_with?(".md", ".txt")
              @errors << "#{rel}: template files must end in .md or .txt"
              next
            end

            content = read_utf8(rel, path)
            next unless content

            key = File.basename(filename, File.extname(filename))
            entries << parse_template(rel, key, content)
          end
          entries.compact
        end

        def parse_template(rel, key, content)
          match = content.match(/\A---\r?\n(.*?)\r?\n---\r?\n?(.*)\z/m)
          unless match
            @errors << "#{rel}: missing YAML front matter delimited by ---"
            return nil
          end

          front = safe_load_yaml(rel, match[1], label: "front matter YAML")
          return nil if front.nil? && @errors.last&.start_with?("#{rel}:")

          body = match[2].to_s.strip
          { "file" => rel, "key" => key, "front" => front, "body" => body }
        end

        def read_samples
          dir = File.join(@root, "sample")
          return {} unless File.directory?(dir) && !File.symlink?(dir)

          result = {}
          Dir.children(dir).sort.each do |filename|
            next if filename.start_with?(".")

            rel = "sample/#{filename}"
            path = safe_file_path(rel)
            next unless path

            unless Schema::SAMPLE_FILE_MAP.key?(filename)
              @errors << "#{rel}: unknown sample file (expected one of #{Schema::SAMPLE_FILE_MAP.keys.join(', ')})"
              next
            end

            csv = Rapport::Importer::CsvFile.read(path)
            result[filename] = { "file" => rel, "headers" => csv.headers, "rows" => csv.rows.map(&:values), "csv" => csv }
          rescue Rapport::Importer::CsvFile::Error => e
            @errors << "#{rel}: invalid CSV (#{e.message})"
          end
          result
        end
    end
  end
end
