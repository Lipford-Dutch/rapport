module Rapport
  module Records
    # Extended v0.2.2+v0.3 workspace operations shared by the CLI, MCP server,
    # and REST API v1. Business rules stay in the ActiveRecord models.
    module Operations
      ARCHIVABLE_TYPES = %w[contact company deal].freeze
      UPSERTABLE_TYPES = %w[contact company deal].freeze

      def archive(type, id, actor:)
        resolve_user(actor)
        kind = canonical_type(type)
        unless ARCHIVABLE_TYPES.include?(kind)
          raise ValidationError.new("Only contacts, companies, and deals can be archived")
        end

        record = find_record!(kind, id)
        record.archive!
        fresh_record(record).to_cli_hash
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def restore(type, id, actor:)
        resolve_user(actor)
        kind = canonical_type(type)
        unless ARCHIVABLE_TYPES.include?(kind)
          raise ValidationError.new("Only contacts, companies, and deals can be restored")
        end

        record = find_record!(kind, id)
        record.restore!
        fresh_record(record).to_cli_hash
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      # Folds the duplicate contact or company into `into` (see RecordMerge).
      # With dry_run, returns the plan and changes nothing.
      def merge(type, id, into:, actor:, agent_name: nil, dry_run: false)
        user = resolve_user(actor)
        kind = canonical_type(type)
        raise ValidationError.new("Only contacts and companies can be merged") unless %w[contact company].include?(kind)

        duplicate = find_record!(kind, id)
        survivor = find_record!(kind, into)
        merger = RecordMerge.new(survivor: survivor, duplicate: duplicate, by: user, agent_name: agent_name)
        result = dry_run ? merger.preview : merger.perform!
        merge_hash(result, dry_run: dry_run)
      rescue RecordMerge::Invalid => e
        raise ValidationError.new(e.message)
      end

      def merge_hash(result, dry_run:)
        {
          dry_run: dry_run,
          survivor_id: result.survivor.id,
          merged_id: result.duplicate_id,
          merged_name: result.duplicate_label,
          fields: result.fields.reject { |f| f.outcome == :same }.map do |f|
            { field: f.key, kept: f.survivor_value, merged: f.duplicate_value, outcome: f.outcome.to_s }
          end,
          moved: result.counts,
          tags_added: result.tags_added,
          notes_added: result.merged_notes,
          survivor: (dry_run ? result.survivor : result.survivor.reload).to_cli_hash
        }
      end

      # Permanently erases a contact, company or deal (owner-only, typed
      # confirmation required; see RecordErase). Local CLI only — never exposed
      # over the REST API or MCP.
      def erase(type, id, confirm:, actor:, agent_name: nil)
        user = resolve_user(actor)
        kind = canonical_type(type)
        raise ValidationError.new("Only contacts, companies, and deals can be erased") unless %w[contact company deal].include?(kind)

        record = find_record!(kind, id)
        result = RecordErase.new(record: record, by: user, agent_name: agent_name).perform!(confirmation: confirm)
        {
          erased: true,
          record_type: result.record_type,
          id: result.record_id,
          unlinked: result.unlinked,
          deleted: result.deleted
        }
      rescue RecordErase::Forbidden, RecordErase::Invalid => e
        raise ValidationError.new(e.message)
      end

      def reopen_task(id, actor:)
        resolve_user(actor)
        task = find_record!("task", id)
        task.reopen!
        fresh_record(task).to_cli_hash
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def reschedule_task(id, due_on:, actor:)
        resolve_user(actor)
        task = find_record!("task", id)
        resolved_date = resolve_due_on!(due_on)
        task.reschedule!(resolved_date)
        fresh_record(task).to_cli_hash
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def pin_activity(id, actor:)
        resolve_user(actor)
        activity = find_record!("activity", id)
        unless activity.pinnable?
          raise ValidationError.new("System entries cannot be pinned")
        end

        activity.pin!
        activity_hash(fresh_record(activity))
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def unpin_activity(id, actor:)
        resolve_user(actor)
        activity = find_record!("activity", id)
        activity.unpin!
        activity_hash(fresh_record(activity))
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def delete_activity(id, actor:)
        user = resolve_user(actor)
        activity = find_record!("activity", id)
        unless activity.deletable_by?(user)
          message = activity.system_entry? ? "This entry was written by rapport and cannot be deleted" : "You can only delete activities you wrote"
          raise ValidationError.new(message)
        end

        deleted_id = activity.id
        activity.destroy!
        { deleted: true, id: deleted_id }
      end

      def upsert(type, attrs, actor:, agent_name: nil, match_by: nil)
        user = resolve_user(actor)
        kind = canonical_type(type)
        unless UPSERTABLE_TYPES.include?(kind)
          raise ValidationError.new("Upsert is only supported for contacts, companies, and deals")
        end

        string_attrs = Attributes.stringify_attrs(attrs)
        attempts = 0
        begin
          attempts += 1
          ActiveRecord::Base.transaction do
            existing = find_upsert_match(kind, string_attrs, match_by: match_by)
            if existing
              update_attrs = string_attrs.dup
              update_attrs.delete("stage_id") if kind == "deal"
              update_attrs.delete("stage_key") if kind == "deal"
              update_attrs.delete("pipeline_id") if kind == "deal"
              update_attrs.delete("pipeline_key") if kind == "deal"
              updated = update(kind, existing.id, update_attrs, actor: user, agent_name: agent_name)
              { action: "updated", record: updated }
            else
              created = create(kind, string_attrs, actor: user, agent_name: agent_name)
              { action: "created", record: created }
            end
          end
        rescue ActiveRecord::RecordNotUnique
          retry if attempts < 3
          raise ValidationError.new("Concurrent upsert conflict; retry the request")
        end
      end

      def deal_stage_changes(id)
        deal = find_record!("deal", id)
        deal.stage_changes.in_order.includes(:from_stage, :to_stage, :changed_by).map do |sc|
          {
            id: sc.id,
            deal_id: sc.deal_id,
            from_stage_id: sc.from_stage_id,
            from_stage_key: sc.from_stage&.key,
            from_stage_name: sc.from_stage&.name,
            to_stage_id: sc.to_stage_id,
            to_stage_key: sc.to_stage&.key,
            to_stage_name: sc.to_stage&.name,
            changed_by_id: sc.changed_by_id,
            changed_by_name: sc.changed_by&.name,
            agent_name: sc.agent_name,
            changed_at: sc.changed_at.utc.iso8601
          }
        end
      end

      def company_timeline(id, limit: DEFAULT_LIMIT, offset: 0, cursor: nil)
        company = find_record!("company", id)
        bounded_limit = (limit.nil? ? DEFAULT_LIMIT : limit.to_i).clamp(1, MAX_LIMIT)
        bounded_offset = [ offset.to_i, 0 ].max

        scope = company.rolled_up_timeline
        if cursor.present?
          scope = Keyset.apply(scope, cursor, specs: Keyset::TIMELINE_SPECS, table_name: "activities", id_dir: :desc)
        elsif bounded_offset.positive?
          scope = scope.offset(bounded_offset)
        end

        fetched = scope.limit(bounded_limit + 1).to_a
        has_more = fetched.size > bounded_limit
        records = fetched.first(bounded_limit)
        next_cursor = has_more && records.last ? Keyset.cursor_for(records.last, specs: Keyset::TIMELINE_SPECS) : nil
        rows = records.map { |a| activity_hash(a) }
        ListResult.new(rows: rows, notes: [], has_more: has_more, next_cursor: next_cursor)
      end

      def describe_schema(record_type: nil, actor: nil)
        user = Rapport::Records.resolve_user(actor) if actor
        {
          # Amounts stay plain numbers; this names the currency they are in.
          currency: Rapport::Money.code,
          custom_fields: describe_fields(record_type),
          pipelines: Pipeline.active.includes(:stages).ordered.map.with_index do |p, index|
            {
              id: p.id,
              key: p.key,
              name: p.name,
              primary: index.zero?,
              pack_name: p.pack_name,
              stages: p.stages.map do |s|
                {
                  id: s.id,
                  key: s.key,
                  name: s.name,
                  position: s.position,
                  probability: s.probability,
                  rotting_days: s.rotting_days,
                  hidden: s.hidden?
                }
              end
            }
          end,
          saved_views: SavedView.visible_to(user).ordered.map do |v|
            {
              id: v.id,
              key: v.key,
              name: v.name,
              record_type: v.record_type,
              filters: v.filters,
              sort: v.sort,
              columns: v.columns,
              group_by: v.group_by,
              pack_name: v.pack_name
            }
          end,
          users: User.active.ordered.map do |u|
            {
              id: u.id,
              name: u.name,
              email_address: u.email_address,
              role: u.role
            }
          end,
          templates: MessageTemplate.active.ordered.map do |t|
            {
              id: t.id,
              key: t.key,
              name: t.name,
              kind: t.kind,
              subject: t.subject,
              pack_name: t.pack_name
            }
          end,
          schedules: TaskSchedule.active.ordered.map do |s|
            {
              id: s.id,
              key: s.key,
              name: s.name,
              start_trigger: s.start_trigger,
              steps: s.step_list,
              pack_name: s.pack_name
            }
          end,
          installed_packs: InstalledPack.order(installed_at: :desc, id: :desc).map do |pack|
            {
              name: pack.name,
              version: pack.version,
              description: pack.description,
              installed_at: pack.installed_at.utc.iso8601
            }
          end
        }
      end

      def today(actor:, scope: "mine")
        user = resolve_user(actor)
        normalized_scope = scope.to_s.strip.downcase
        unless normalized_scope.empty? || Today::SCOPES.include?(normalized_scope)
          raise ValidationError.new("scope must be one of: #{Today::SCOPES.join(', ')}")
        end

        board = Today.new(member: user, scope: normalized_scope.presence)
        {
          scope: board.scope,
          date: board.date.iso8601,
          summary: {
            open_count: board.open_count.to_i,
            open_value: board.open_value.to_f,
            won_count: board.won_count.to_i,
            won_value: board.won_value.to_f,
            attention_count: board.attention_count.to_i,
            open_task_count: board.open_task_count.to_i,
            taskless_count: board.taskless_count.to_i,
            caught_up: board.caught_up?
          },
          tasks: board.tasks.map(&:to_cli_hash),
          rotting_deals: board.rotting_deals.map(&:to_cli_hash),
          taskless_deals: board.first_taskless_deals.map(&:to_cli_hash)
        }
      end

      def report_summary(pipeline: nil, range: Rapport::Reports::Summary::DEFAULT_RANGE)
        target_pipeline = if pipeline.present?
          find_pipeline!("deal", pipeline)
        else
          Pipeline.current
        end
        unless target_pipeline
          raise NotFound.new("No active pipeline found")
        end

        normalized_range = range.to_s.strip.downcase
        if normalized_range.present? && !Rapport::Reports::Summary::RANGES.key?(normalized_range)
          raise ValidationError.new("range must be one of: #{Rapport::Reports::Summary::RANGES.keys.join(', ')}")
        end

        summary = Rapport::Reports::Summary.new(
          pipeline: target_pipeline,
          range: normalized_range.presence || Rapport::Reports::Summary::DEFAULT_RANGE
        )

        {
          pipeline: { id: target_pipeline.id, key: target_pipeline.key, name: target_pipeline.name },
          range: summary.range,
          range_label: summary.range_label,
          today: summary.today.iso8601,
          open_pipeline: {
            count: summary.open_count,
            value: summary.open_value.to_f,
            weighted_value: summary.weighted_value.to_f,
            probabilities_set: summary.probabilities_set?,
            stages: summary.stage_rows.map do |row|
              {
                stage_id: row.stage.id,
                stage_key: row.stage.key,
                stage_name: row.stage.name,
                probability: row.stage.probability,
                count: row.count,
                value: row.value.to_f,
                share: row.share.round(4),
                weighted: row.weighted.to_f
              }
            end
          },
          forecast: summary.forecast_rows.map do |row|
            {
              key: row.key.is_a?(Date) ? row.key.strftime("%Y-%m") : row.key.to_s,
              label: row.label,
              count: row.count,
              value: row.value.to_f,
              weighted: row.weighted.to_f
            }
          end,
          conversions: summary.conversion_rows.map do |row|
            {
              stage_id: row.stage.id,
              stage_key: row.stage.key,
              stage_name: row.stage.name,
              reached: row.reached,
              moved_on: row.moved_on,
              rate: row.rate&.round(4),
              average_seconds: row.seconds&.round(1)
            }
          end,
          closed: {
            won_count: summary.won_count,
            won_value: summary.won_value.to_f,
            lost_count: summary.lost_count,
            lost_value: summary.lost_value.to_f,
            win_rate: summary.win_rate&.round(4),
            months: summary.month_rows.map do |row|
              {
                month: row.month.strftime("%Y-%m"),
                won_count: row.won_count,
                won_value: row.won_value.to_f,
                lost_count: row.lost_count,
                lost_value: row.lost_value.to_f
              }
            end,
            lost_reasons: summary.lost_reasons.map do |row|
              { reason: row.reason, count: row.count, value: row.value.to_f }
            end
          },
          activity: {
            total: summary.activity_total,
            members: summary.member_rows.map do |row|
              { name: row.name, counts: row.counts, total: row.total }
            end
          }
        }
      end

      def render_template(key_or_id, subject_type:, subject_id:, actor:)
        user = resolve_user(actor)
        template = find_template!(key_or_id)
        subject = Attributes.find_subject!(subject_type, subject_id)
        rendered = template.render_for(subject, user: user)

        {
          template_id: template.id,
          template_key: template.key,
          template_name: template.name,
          kind: template.kind,
          activity_kind: template.activity_kind,
          subject: rendered.subject,
          body: rendered.body,
          recipient_email: rendered.email,
          recipient_phone: rendered.phone,
          unfilled: rendered.unfilled
        }
      end

      def start_schedule(key_or_id, subject_type:, subject_id:, actor:, owner_id: nil, start_date: nil, agent_name: nil)
        user = resolve_user(actor)
        schedule = find_schedule!(key_or_id)
        subject = Attributes.find_subject!(subject_type, subject_id)
        owner = if owner_id.present?
          parsed = Attributes.parse_id(owner_id)
          found = parsed && User.find_by(id: parsed)
          raise UserNotFound.new("Owner ##{owner_id} not found") unless found

          validate_active_user!(found)
        else
          subject.respond_to?(:owner) && subject.owner&.active? ? subject.owner : user
        end

        date = start_date.present? ? parse_iso_date!(start_date, field: "start_date") : Date.current
        run = schedule.start_for!(subject, owner: owner, by: user, start_date: date, agent_name: agent_name)
        schedule_run_hash(run.reload)
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def stop_schedule_run(id, actor:, agent_name: nil)
        user = resolve_user(actor)
        parsed = Attributes.parse_id(id)
        run = parsed && ScheduleRun.includes(:task_schedule, :tasks).find_by(id: parsed)
        raise NotFound.new("Schedule run ##{id} not found") unless run

        removed = run.stop!(by: user, agent_name: agent_name)
        schedule_run_hash(run.reload).merge(removed_tasks: removed)
      rescue ActiveRecord::RecordInvalid => e
        raise ValidationError.new(e.record.errors.full_messages)
      end

      def activity_hash(activity)
        activity.to_cli_hash.merge(pinned_at: activity.pinned_at&.utc&.iso8601)
      end

      def schedule_run_hash(run)
        {
          id: run.id,
          task_schedule_id: run.task_schedule_id,
          schedule_key: run.task_schedule&.key,
          schedule_name: run.task_schedule&.name,
          subject_type: run.subject_type,
          subject_id: run.subject_id,
          started_by_id: run.started_by_id,
          started_on: run.started_on.iso8601,
          stopped_at: run.stopped_at&.utc&.iso8601,
          running: run.running?,
          tasks: run.tasks.ordered.map(&:to_cli_hash)
        }
      end

      def find_template!(key_or_id)
        raw = key_or_id.to_s.strip
        raise ValidationError.new("Template key or id is required") if raw.empty?

        template = MessageTemplate.find_by(key: raw.downcase)
        template ||= MessageTemplate.find_by(id: Attributes.parse_id(raw)) if Attributes.parse_id(raw)
        raise NotFound.new("Template '#{key_or_id}' not found") unless template

        template
      end

      def find_schedule!(key_or_id)
        raw = key_or_id.to_s.strip
        raise ValidationError.new("Schedule key or id is required") if raw.empty?

        schedule = TaskSchedule.find_by(key: raw.downcase)
        schedule ||= TaskSchedule.find_by(id: Attributes.parse_id(raw)) if Attributes.parse_id(raw)
        raise NotFound.new("Schedule '#{key_or_id}' not found") unless schedule

        schedule
      end

      def resolve_due_on!(due_on)
        raw = due_on.to_s.strip
        raise ValidationError.new("due_on is required") if raw.empty?

        if Task::RESCHEDULE_PRESETS.include?(raw.downcase)
          return Task.preset_due_on(raw.downcase, Date.current)
        end

        parse_iso_date!(raw, field: "due_on")
      end

      def parse_iso_date!(raw, field: "date")
        str = raw.to_s.strip
        unless /\A\d{4}-\d{2}-\d{2}\z/.match?(str)
          raise ValidationError.new("#{field} must be a valid date (YYYY-MM-DD)")
        end

        Date.iso8601(str)
      rescue Date::Error
        raise ValidationError.new("#{field} must be a valid date (YYYY-MM-DD)")
      end

      def find_upsert_match(kind, attrs, match_by: nil)
        by = match_by.to_s.strip.downcase.presence
        if by
          return find_upsert_by_field(kind, attrs, by)
        end

        if attrs["external_id"].present?
          found = MODELS.fetch(kind).find_by(external_id: attrs["external_id"].to_s.strip)
          return found if found
        end

        case kind
        when "contact"
          email = attrs["email"].to_s.strip.downcase.presence
          Contact.where("LOWER(email) = ?", email).first if email
        when "company"
          if attrs["website"].present? && (host = Company.website_key(attrs["website"]))
            pattern = "%#{Company.sanitize_sql_like(host)}%"
            matched = Company.where("website LIKE ? ESCAPE '\\'", pattern).find { |c| Company.website_key(c.website) == host }
            return matched if matched
          end
          name = attrs["name"].to_s.strip.downcase.presence
          Company.where("LOWER(TRIM(name)) = ?", name).first if name
        end
      end

      def find_upsert_by_field(kind, attrs, field)
        case field
        when "external_id"
          val = attrs["external_id"].to_s.strip.presence
          val ? MODELS.fetch(kind).find_by(external_id: val) : nil
        when "email"
          raise ValidationError.new("match_by=email is only supported for contacts") unless kind == "contact"

          val = attrs["email"].to_s.strip.downcase.presence
          val ? Contact.where("LOWER(email) = ?", val).first : nil
        when "website"
          raise ValidationError.new("match_by=website is only supported for companies") unless kind == "company"

          host = Company.website_key(attrs["website"])
          return nil unless host

          pattern = "%#{Company.sanitize_sql_like(host)}%"
          Company.where("website LIKE ? ESCAPE '\\'", pattern).find { |c| Company.website_key(c.website) == host }
        when "name"
          raise ValidationError.new("match_by=name is only supported for companies") unless kind == "company"

          val = attrs["name"].to_s.strip.downcase.presence
          val ? Company.where("LOWER(TRIM(name)) = ?", val).first : nil
        else
          raise ValidationError.new("Unsupported match_by field: #{field}")
        end
      end
    end
  end
end
