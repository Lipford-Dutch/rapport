module Rapport
  module Packs
    # Applies a validated Pack inside one transaction. Additive and idempotent:
    # creates missing rows by key (pipelines, stages, custom fields, templates
    # and schedules keep their in-app edits when already present; existing
    # choice fields only gain missing options), never deletes anything, and
    # never changes a custom field's type or key.
    class Installer
      Result = Data.define(:success?, :pack, :installed_pack, :errors, :unchanged?, :notes)

      # primary: true makes the pack's first pipeline the primary one.
      def self.install(dir, sample: false, force: false, owner: nil, primary: false)
        new(dir, sample: sample, force: force, owner: owner, primary: primary).install
      end

      def initialize(dir, sample: false, force: false, owner: nil, primary: false)
        @dir = dir
        @sample = sample
        @force = force
        @owner = owner
        @primary = primary
      end

      def install
        @notes = []
        @created_pipeline_keys = Set.new
        pack = Loader.load(@dir)
        errors = Validator.validate(pack, check_db: true)
        return failure(pack, errors) if errors.any?

        existing = InstalledPack.find_by(name: pack.name)
        if existing
          existing_ver = existing.semver
          new_ver = Gem::Version.new(pack.version)

          if new_ver < existing_ver && !@force
            return failure(pack, [ "pack.yml: version: cannot downgrade #{pack.name} from #{existing.version} to #{pack.version} without --force" ])
          end

          if new_ver == existing_ver && !@force
            moved = false
            ActiveRecord::Base.transaction do
              moved = make_primary(pack)
              SampleLoader.load(pack, owner: @owner) if @sample
            end
            return Result.new(success?: true, pack: pack, installed_pack: existing, errors: [], unchanged?: !@sample && !moved, notes: @notes)
          end
        end

        installed = nil
        ActiveRecord::Base.transaction do
          install_pipelines(pack)
          install_fields(pack)
          Current.clear_custom_fields_cache
          install_views(pack)
          install_templates(pack)
          install_schedules(pack)
          installed = record_installation(pack, existing)
          make_primary(pack)
          SampleLoader.load(pack, owner: @owner) if @sample
        end

        Current.clear_custom_fields_cache
        Result.new(success?: true, pack: pack, installed_pack: installed, errors: [], unchanged?: false, notes: @notes)
      rescue ActiveRecord::RecordInvalid, SampleLoader::Error => e
        Current.clear_custom_fields_cache
        failure(pack, [ e.message ])
      end

      private
        def failure(pack, errors)
          Result.new(success?: false, pack: pack, installed_pack: nil, errors: errors, unchanged?: false, notes: [])
        end

        # True when the pack's primary pipeline was not already primary.
        # --primary promotes the marked (or first) pipeline even if it already
        # exists; primary: true in pipelines.yml promotes only when this install
        # created that pipeline, so a reinstall never overrides an app choice.
        def make_primary(pack)
          marked = Array(pack.pipelines).find { |p| p.is_a?(Hash) && p["primary"] == true }
          key =
            if @primary
              (marked || Array(pack.pipelines).first)&.dig("key")
            elsif marked && @created_pipeline_keys.include?(marked["key"])
              marked["key"]
            end
          pipeline = key && Pipeline.find_by(key: key)
          return false if pipeline.nil? || pipeline.primary?
          # A pack may carry another pack's pipeline as it stands, never promote it.
          if pipeline.pack_name.present? && pipeline.pack_name != pack.name
            @notes << "did not make pipeline #{pipeline.key.inspect} primary: it belongs to the #{pipeline.pack_name} pack"
            return false
          end

          pipeline.restore! if pipeline.archived?
          pipeline.make_primary!
          true
        end

        # A pipeline belongs to the pack that installed it. A new one goes after
        # the others; an existing one keeps its name and place (see Pipeline#make_primary!).
        def install_pipelines(pack)
          next_position = (Pipeline.maximum(:position) || -1) + 1
          Array(pack.pipelines).each do |pdata|
            pipeline = Pipeline.find_or_initialize_by(key: pdata["key"])
            pipeline.pack_name ||= pack.name
            if pipeline.new_record?
              pipeline.name = pdata["name"]
              pipeline.position = next_position
              next_position += 1
              @created_pipeline_keys << pipeline.key
            end
            pipeline.save! if pipeline.new_record? || pipeline.changed?

            install_stages(pipeline, Array(pdata["stages"]))
          end
        end

        # Owners rename, reorder, weigh and hide stages in the app, so a stage
        # already there is left exactly as it is. A missing one goes in after
        # the stage the pack lists before it (first, when it lists none).
        def install_stages(pipeline, list)
          order = pipeline.stages.reload.to_a
          missing = list.reject { |sdata| order.any? { |stage| stage.key == sdata["key"] } }
          return if missing.empty?

          list.each_with_index do |sdata, index|
            next unless missing.include?(sdata)

            before = list.first(index).last
            place = before ? order.index { |stage| stage.key == before["key"] } + 1 : 0
            order.insert(place, pipeline.stages.create!(
              key: sdata["key"], name: sdata["name"], position: order.size, hidden: sdata["hidden"] == true,
              probability: sdata["probability"], rotting_days: sdata["rotting_days"]
            ))
          end
          pipeline.place_stages!(order)
        end

        # Existing fields keep their in-app edits (label, required, group,
        # position, options). For choice fields, only options the pack has and
        # the field lacks are appended.
        def install_fields(pack)
          return unless pack.fields.is_a?(Hash)

          pack.fields.each do |type_key, list|
            record_type = Schema::RECORD_TYPE_MAP[type_key.to_s]
            next unless record_type

            Array(list).each_with_index do |fdata, idx|
              field = CustomField.find_or_initialize_by(record_type: record_type, key: fdata["key"])
              if field.new_record?
                field.field_type = fdata["type"]
                field.label = fdata["label"]
                field.options = CustomField::CHOICE_TYPES.include?(fdata["type"]) ? Array(fdata["options"]) : []
                field.required = fdata["required"] == true
                field.group_name = fdata["group"]
                field.position = idx
                field.pack_name = pack.name
              elsif CustomField::CHOICE_TYPES.include?(field.field_type)
                existing_options = Array(field.options)
                missing = Array(fdata["options"]) - existing_options
                field.options = existing_options + missing if missing.any?
              end
              field.save! if field.new_record? || field.changed?
            end
          end
        end

        def install_views(pack)
          return unless pack.views.is_a?(Hash)

          pack.views.each do |type_key, list|
            record_type = Schema::RECORD_TYPE_MAP[type_key.to_s]
            next unless record_type

            Array(list).each_with_index do |vdata, idx|
              view = SavedView.find_or_initialize_by(record_type: record_type, key: vdata["key"])
              next if view.persisted? && !view.shared?

              view.shared = true
              view.name = vdata["name"]
              view.position = idx
              view.pack_name = pack.name
              if view.new_record?
                view.filters = Array(vdata["filters"])
                view.sort = vdata["sort"].is_a?(Hash) ? vdata["sort"] : {}
                view.columns = Array(vdata["columns"])
                view.group_by = vdata["group_by"]
              end
              view.save! if view.new_record? || view.changed?
            end
          end
        end

        def install_templates(pack)
          # Templates are edited and archived in the app, so only a missing
          # template is created; an existing one (edited, archived or written
          # by hand under the same key) is left as it is.
          Array(pack.templates).each do |tdata|
            tpl = MessageTemplate.find_or_initialize_by(key: tdata["key"])
            next unless tpl.new_record?

            tpl.name = tdata["front"]["name"]
            tpl.kind = tdata["front"]["kind"]
            tpl.subject = tdata["front"]["subject"]
            tpl.body = tdata["body"]
            tpl.pack_name = pack.name
            tpl.save!
          end
        end

        # Like templates, schedules are edited and archived in the app: only a
        # missing schedule is created, in the order the pack lists them.
        def install_schedules(pack)
          Array(pack.schedules).each do |sdata|
            schedule = TaskSchedule.find_or_initialize_by(key: sdata["key"])
            next unless schedule.new_record?

            schedule.name = sdata["name"]
            schedule.start_trigger = sdata["start"]
            schedule.steps = Array(sdata["steps"]).map { |step| step.slice(*Schema::SCHEDULE_STEP_KEYS) }
            schedule.pack_name = pack.name
            schedule.save!
          end
        end

        def record_installation(pack, existing)
          record = existing || InstalledPack.new(name: pack.name)
          record.version = pack.version
          record.description = pack.description
          record.source_note = pack.source_note
          if record.new_record? || record.changed?
            record.installed_at = Time.current
            record.save!
          end
          record
        end
    end
  end
end
