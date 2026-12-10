module Api
  module V1
    # Executes up to 100 CRM write operations in one HTTP request.
    # Supports `atomic: true` (rollback all operations if any fails) or
    # best-effort per-operation results (default).
    class BulkController < BaseController
      MAX_OPERATIONS = 100

      def create
        body = json_body_attributes
        operations = body["operations"]
        unless operations.is_a?(Array) && operations.any?
          raise Rapport::Records::ValidationError.new("operations must be a non-empty array")
        end
        if operations.size > MAX_OPERATIONS
          raise Rapport::Records::ValidationError.new("Bulk requests support at most #{MAX_OPERATIONS} operations")
        end

        atomic = body["atomic"] == true
        results = if atomic
          execute_atomic(operations)
        else
          operations.each_with_index.map { |op, index| execute_one(op, index) }
        end

        succeeded = results.count { |r| r[:ok] }
        failed = results.size - succeeded
        status = if atomic && failed.positive?
          :unprocessable_content
        else
          :ok
        end

        render json: {
          atomic: atomic,
          total: results.size,
          succeeded: succeeded,
          failed: failed,
          results: results
        }, status: status
      end

      private
        def execute_atomic(operations)
          results = []
          ActiveRecord::Base.transaction do
            operations.each_with_index do |op, index|
              result = execute_one(op, index)
              results << result
              raise ActiveRecord::Rollback unless result[:ok]
            end
          end
          results
        end

        def execute_one(op, index)
          unless op.is_a?(Hash)
            return { index: index, ok: false, error: { code: "invalid", message: "Operation must be an object" } }
          end

          action = op["op"].to_s.strip.downcase
          data = dispatch_operation(action, op)
          { index: index, op: action, ok: true, data: data }
        rescue Rapport::Records::Error => e
          { index: index, op: op["op"].to_s, ok: false, error: { code: e.code.to_s, message: e.message } }
        end

        def dispatch_operation(action, op)
          agent = api_agent_name
          case action
          when "create"
            Rapport::Records.create(op["type"], op["fields"] || {}, actor: Current.user, agent_name: agent)
          when "update"
            Rapport::Records.update(op["type"], op["id"], op["fields"] || {}, actor: Current.user, agent_name: agent)
          when "upsert"
            Rapport::Records.upsert(op["type"], op["fields"] || {}, match_by: op["match_by"], actor: Current.user, agent_name: agent)
          when "archive"
            Rapport::Records.archive(op["type"], op["id"], actor: Current.user)
          when "restore"
            Rapport::Records.restore(op["type"], op["id"], actor: Current.user)
          when "move_deal"
            Rapport::Records.move_deal(op["id"] || op["deal_id"], stage: op["stage_key"] || op["stage"], actor: Current.user, agent_name: agent)
          when "advance_deal"
            Rapport::Records.advance_deal(op["id"] || op["deal_id"], actor: Current.user, agent_name: agent)
          when "win_deal"
            Rapport::Records.win_deal(op["id"] || op["deal_id"], actor: Current.user, agent_name: agent)
          when "lose_deal"
            Rapport::Records.lose_deal(op["id"] || op["deal_id"], reason: op["reason"], actor: Current.user, agent_name: agent)
          when "reopen_deal"
            Rapport::Records.reopen_deal(op["id"] || op["deal_id"], actor: Current.user, agent_name: agent)
          when "complete_task"
            Rapport::Records.complete_task(op["id"] || op["task_id"], actor: Current.user)
          when "reopen_task"
            Rapport::Records.reopen_task(op["id"] || op["task_id"], actor: Current.user)
          when "reschedule_task"
            Rapport::Records.reschedule_task(op["id"] || op["task_id"], due_on: op["due_on"], actor: Current.user)
          when "log_activity"
            Rapport::Records.log_activity(
              subject_type: op["subject_type"],
              subject_id: op["subject_id"],
              kind: op["kind"],
              body: op["body"],
              occurred_at: op["occurred_at"],
              actor: Current.user,
              agent_name: agent
            )
          when "pin_activity"
            Rapport::Records.pin_activity(op["id"] || op["activity_id"], actor: Current.user)
          when "unpin_activity"
            Rapport::Records.unpin_activity(op["id"] || op["activity_id"], actor: Current.user)
          when "delete_activity"
            Rapport::Records.delete_activity(op["id"] || op["activity_id"], actor: Current.user)
          else
            raise Rapport::Records::ValidationError.new("Unsupported bulk operation: #{action}")
          end
        end
    end
  end
end
