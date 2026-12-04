require "fileutils"

module Rapport
  module Packs
    # Exports the current database's pipelines, active custom fields, saved views,
    # and message templates as a canonical pack folder.
    class Exporter
      Result = Data.define(:success?, :dir, :files, :error)

      def self.export(dir, force: false, name: nil, version: nil, description: nil, source_note: nil)
        new(dir, force: force, name: name, version: version, description: description, source_note: source_note).export
      end

      def initialize(dir, force: false, name: nil, version: nil, description: nil, source_note: nil)
        @dir = dir.to_s
        @force = force
        @name = name
        @version = version
        @description = description
        @source_note = source_note
      end

      def export
        if Dir.exist?(@dir) && !Dir.empty?(@dir) && !@force
          return Result.new(success?: false, dir: @dir, files: [], error: "target directory is not empty (use --force to overwrite): #{@dir}")
        end

        FileUtils.mkdir_p(@dir)
        written = []

        written << write_yaml("pack.yml", build_meta)

        pipelines = build_pipelines
        written << write_yaml("pipelines.yml", pipelines) if pipelines.any?

        fields = build_fields
        written << write_yaml("fields.yml", fields) if fields.any?

        views = build_views
        written << write_yaml("views.yml", views) if views.any?

        written.concat(write_templates)

        Result.new(success?: true, dir: @dir, files: written, error: nil)
      end

      private
        def write_yaml(rel, data)
          path = File.join(@dir, rel)
          File.write(path, CanonicalYaml.dump(data), encoding: "UTF-8")
          rel
        end

        def build_meta
          latest = InstalledPack.latest
          meta = {
            "name" => @name || latest&.name || "custom-pack",
            "version" => @version || latest&.version || "1.0.0",
            "description" => @description || latest&.description || "Exported from rapport",
            "format" => Schema::FORMAT_VERSION
          }
          note = @source_note || latest&.source_note
          meta["source_note"] = note if note.present?
          meta
        end

        def build_pipelines
          Pipeline.active.ordered.includes(:stages).map do |pipeline|
            {
              "key" => pipeline.key,
              "name" => pipeline.name,
              "stages" => pipeline.stages.map { |s| { "key" => s.key, "name" => s.name } }
            }
          end
        end

        def build_fields
          result = {}
          Schema::RECORD_TYPE_MAP.each do |type_key, record_type|
            fields = CustomField.for_record_type(record_type).active.ordered.map do |f|
              entry = { "key" => f.key, "label" => f.label, "type" => f.field_type }
              entry["options"] = Array(f.options) if f.field_type == "select"
              entry["required"] = true if f.required?
              entry["group"] = f.group_name if f.group_name.present?
              entry
            end
            result[type_key] = fields if fields.any?
          end
          result
        end

        def build_views
          result = {}
          Schema::RECORD_TYPE_MAP.each do |type_key, record_type|
            views = SavedView.for_record_type(record_type).ordered.map do |v|
              entry = { "key" => v.key, "name" => v.name }
              if v.filter_list.any?
                entry["filters"] = v.filter_list.map do |f|
                  fh = { "field" => f["field"], "op" => f["op"] }
                  fh["value"] = f["value"] unless SavedView::VALUELESS_OPS.include?(f["op"])
                  fh
                end
              end
              if v.sort_field.present?
                entry["sort"] = { "field" => v.sort_field, "direction" => v.sort_direction || "asc" }
              end
              entry["columns"] = v.column_list if v.column_list.any?
              entry
            end
            result[type_key] = views if views.any?
          end
          result
        end

        def write_templates
          templates = MessageTemplate.ordered.to_a
          return [] if templates.empty?

          tpl_dir = File.join(@dir, "templates")
          FileUtils.mkdir_p(tpl_dir)
          templates.map do |tpl|
            rel = "templates/#{tpl.key}.md"
            front = CanonicalYaml.dump("name" => tpl.name, "kind" => tpl.kind)
            content = "#{front}---\n\n#{tpl.body.strip}\n"
            File.write(File.join(@dir, rel), content, encoding: "UTF-8")
            rel
          end
        end
    end
  end
end
