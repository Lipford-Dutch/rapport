require "fileutils"

module Rapport
  module Packs
    # Exports the current database's pipelines, active custom fields, saved views,
    # message templates and task schedules as a canonical pack folder.
    class Exporter
      # notes: sentences about what was left out, for the person exporting.
      Result = Data.define(:success?, :dir, :files, :error, :notes)
      MIXED_NAME = "custom-pack"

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
        if Dir.exist?(@dir) && Dir.children(@dir).any? { |name| !name.start_with?(".") } && !@force
          return Result.new(success?: false, dir: @dir, files: [], notes: [],
            error: "target directory is not empty (use --force to overwrite): #{@dir}")
        end

        FileUtils.mkdir_p(@dir)
        written = []
        @notes = []

        written << write_yaml("pack.yml", build_meta)

        pipelines = build_pipelines
        written << write_yaml("pipelines.yml", pipelines) if pipelines.any?

        fields = build_fields
        written << write_yaml("fields.yml", fields) if fields.any?

        views = build_views
        written << write_yaml("views.yml", views) if views.any?

        written.concat(write_templates)

        schedules = build_schedules
        written << write_yaml("schedules.yml", schedules) if schedules.any?

        Result.new(success?: true, dir: @dir, files: written, error: nil, notes: @notes)
      end

      private
        def write_yaml(rel, data)
          path = File.join(@dir, rel)
          File.write(path, CanonicalYaml.dump(data), encoding: "UTF-8")
          rel
        end

        # A setup with pipelines from more than one pack is no longer any one of
        # them: it is exported under a name of its own, never the latest pack's.
        def build_meta
          latest = mixed? ? nil : InstalledPack.latest
          meta = {
            "name" => @name || latest&.name || MIXED_NAME,
            "version" => @version || latest&.version || "1.0.0",
            "description" => @description || latest&.description || "Exported from rapport",
            "format" => Schema::FORMAT_VERSION
          }
          note = @source_note || latest&.source_note
          meta["source_note"] = note if note.present?
          meta
        end

        def mixed?
          Pipeline.active.where.not(pack_name: [ nil, "" ]).distinct.count(:pack_name) > 1
        end

        def build_pipelines
          active = Pipeline.active.ordered.includes(:stages).to_a
          record_primary = active.size > 1
          active.map do |pipeline|
            entry = {
              "key" => pipeline.key,
              "name" => pipeline.name
            }
            entry["primary"] = true if record_primary && pipeline.primary?
            entry["stages"] = pipeline.stages.map do |s|
              { "key" => s.key, "name" => s.name, **({ "hidden" => true } if s.hidden?).to_h,
                **({ "probability" => s.probability } unless s.probability.nil?).to_h,
                **({ "rotting_days" => s.rotting_days } unless s.rotting_days.nil?).to_h }
            end
            entry
          end
        end

        def build_fields
          result = {}
          Schema::RECORD_TYPE_MAP.each do |type_key, record_type|
            fields = CustomField.for_record_type(record_type).active.ordered.map do |f|
              entry = { "key" => f.key, "label" => f.label, "type" => f.field_type }
              entry["options"] = Array(f.options) if f.choices?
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
            exported = exported_field_names(record_type)
            views = SavedView.where(shared: true).for_record_type(record_type).ordered.filter_map do |v|
              retired = v.filter_list.map { |f| f["field"] }.select { |name| retired_field?(name, exported) }
              if retired.any?
                @notes << "left out the #{type_key} view #{v.key.inspect}: it filters on #{retired.uniq.join(', ')}, which is retired"
                next
              end

              entry = { "key" => v.key, "name" => v.name }
              if v.filter_list.any?
                entry["filters"] = v.filter_list.map do |f|
                  fh = { "field" => f["field"], "op" => f["op"] }
                  fh["value"] = f["value"] unless SavedView::VALUELESS_OPS.include?(f["op"])
                  fh
                end
              end
              dropped = []
              if v.sort_field.present?
                if retired_field?(v.sort_field, exported)
                  dropped << v.sort_field
                else
                  entry["sort"] = { "field" => v.sort_field, "direction" => v.sort_direction || "asc" }
                end
              end
              columns = v.column_list.reject { |name| retired_field?(name, exported) }
              dropped.concat(v.column_list - columns)
              entry["columns"] = columns if columns.any?
              if v.group_by.present?
                if retired_field?(v.group_by, exported)
                  dropped << v.group_by
                else
                  entry["group_by"] = v.group_by
                end
              end
              if dropped.any?
                @notes << "the #{type_key} view #{v.key.inspect} is exported without #{dropped.uniq.join(', ')}, which is retired"
              end
              entry
            end
            result[type_key] = views if views.any?
          end
          result
        end

        # A view may still name a custom field that has since been retired; the
        # export holds active fields only, so the pack would not validate.
        def exported_field_names(record_type)
          CustomField.for_record_type(record_type).active.pluck(:key).map { |key| "custom.#{key}" }
        end

        def retired_field?(name, exported)
          key = Rapport::Views::Query.extract_custom_key(name)
          key.present? && !exported.include?("custom.#{key}")
        end

        # Active schedules in the order they were made. A step naming a template
        # the export leaves out (archived or missing) keeps its task without the
        # template, so the exported pack still validates.
        def build_schedules
          exported_templates = MessageTemplate.active.pluck(:key).to_set
          TaskSchedule.active.ordered.map do |schedule|
            steps = schedule.step_list.map do |step|
              entry = { "day" => step["day"], "title" => step["title"] }
              template = step["template"]
              if template.present? && exported_templates.include?(template)
                entry["template"] = template
              elsif template.present?
                @notes << "the schedule #{schedule.key.inspect} is exported without the template #{template.inspect}, which is archived or missing"
              end
              entry
            end
            { "key" => schedule.key, "name" => schedule.name, "start" => schedule.start_trigger, "steps" => steps }
          end
        end

        def write_templates
          # Archived templates stay out: installing the export would bring them back.
          templates = MessageTemplate.active.ordered.to_a
          return [] if templates.empty?

          tpl_dir = File.join(@dir, "templates")
          FileUtils.mkdir_p(tpl_dir)
          templates.map do |tpl|
            rel = "templates/#{tpl.key}.md"
            front = CanonicalYaml.dump({ "name" => tpl.name, "kind" => tpl.kind, "subject" => tpl.subject }.compact)
            content = "#{front}---\n\n#{tpl.body.strip}\n"
            File.write(File.join(@dir, rel), content, encoding: "UTF-8")
            rel
          end
        end
    end
  end
end
