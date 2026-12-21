module Rapport
  module Api
    # Component schemas for the OpenAPI 3.1 document built by OpenapiBuilder.
    module OpenapiSchemas
      module_function

      def build
        {
          "Problem" => problem_schema,
          "MeResponse" => me_response_schema,
          "SchemaResponse" => {
            type: "object", properties: { currency: currency_prop }, required: %w[currency]
          },
          "EventsResponse" => events_response_schema,
          "Contact" => contact_schema,
          "ContactInput" => contact_input_schema,
          "Company" => company_schema,
          "CompanyInput" => company_input_schema,
          "Deal" => deal_schema,
          "DealInput" => deal_input_schema,
          "DealMoveInput" => {
            type: "object",
            properties: {
              stage_key: { type: "string" },
              stage: { type: "string" },
              stage_id: { type: "integer" }
            }
          },
          "DealLoseInput" => {
            type: "object",
            properties: {
              reason: { type: "string" },
              lost_reason: { type: "string" }
            }
          },
          "Task" => task_schema,
          "TaskInput" => task_input_schema,
          "TaskRescheduleInput" => {
            type: "object",
            properties: {
              due_on: { type: "string", description: "YYYY-MM-DD date or preset (tomorrow, next_week)" },
              preset: { type: "string", enum: Task::RESCHEDULE_PRESETS }
            }
          },
          "Activity" => activity_schema,
          "ActivityInput" => activity_input_schema,
          "TemplateRenderInput" => {
            type: "object",
            properties: {
              subject_type: { type: "string", enum: %w[contact company deal Contact Company Deal] },
              subject_id: { type: "integer" }
            },
            required: %w[subject_type subject_id]
          },
          "TemplateRenderResponse" => template_render_response_schema,
          "ScheduleStartInput" => {
            type: "object",
            properties: {
              subject_type: { type: "string", enum: %w[contact deal Contact Deal] },
              subject_id: { type: "integer" },
              owner_id: { type: [ "integer", "null" ] },
              start_date: { type: [ "string", "null" ], format: "date" }
            },
            required: %w[subject_type subject_id]
          },
          "BulkInput" => {
            type: "object",
            properties: {
              atomic: { type: "boolean" },
              operations: {
                type: "array",
                minItems: 1,
                maxItems: 100,
                items: {
                  type: "object",
                  properties: {
                    op: { type: "string" },
                    type: { type: "string" },
                    id: { type: "integer" },
                    fields: { type: "object" }
                  },
                  required: %w[op]
                }
              }
            },
            required: %w[operations]
          },
          "FileUploadInput" => {
            type: "object",
            properties: {
              file: { type: "string", format: "binary" },
              files: { type: "array", items: { type: "string", format: "binary" } }
            }
          },
          "DomainEvent" => domain_event_schema,
          "SearchResult" => search_result_schema
        }
      end

      def str = { type: "string" }
      def opt_str = { type: [ "string", "null" ] }
      def int = { type: "integer" }
      def opt_int = { type: [ "integer", "null" ] }
      def dt = { type: "string", format: "date-time" }
      def opt_dt = { type: [ "string", "null" ], format: "date-time" }
      def opt_date = { type: [ "string", "null" ], format: "date" }
      def url_prop = { type: "string", format: "uri", readOnly: true }
      def tags_prop = { type: "array", items: { type: "string" } }

      # A rendered template; unfilled lists what to write before sending.
      def template_render_response_schema
        unfilled = {
          type: "object",
          properties: {
            variable: { type: "string", description: "The variable as written between the braces, or the words of a [fill-in]" },
            reason: { type: "string", enum: %w[empty unknown fill_in] }
          },
          required: %w[variable reason]
        }
        data = {
          type: "object",
          properties: {
            template_id: int, template_key: str, template_name: str, kind: str, activity_kind: str,
            subject: opt_str, body: str, recipient_email: opt_str, recipient_phone: opt_str,
            unfilled: { type: "array", items: unfilled }
          },
          required: %w[template_id template_key subject body unfilled]
        }
        { type: "object", properties: { data: data }, required: %w[data] }
      end

      def problem_schema
        {
          type: "object",
          properties: {
            type: str,
            title: str,
            status: int,
            detail: str,
            instance: str,
            errors: { type: "array", items: str }
          },
          required: %w[type title status detail]
        }
      end

      # The workspace currency's ISO code; amounts elsewhere are plain numbers in it.
      def currency_prop
        { type: "string", enum: Rapport::Money.codes,
          description: "The workspace currency (ISO 4217); every amount is a plain number in it." }
      end

      def me_response_schema
        {
          type: "object",
          properties: {
            user: {
              type: "object",
              properties: { id: int, name: str, email_address: str, role: str },
              required: %w[id name email_address role]
            },
            token: {
              type: "object",
              properties: { id: int, name: str, prefix: str, agent_label: opt_str, access_level: str, expires_at: opt_dt },
              required: %w[id name prefix access_level]
            },
            instance: {
              type: "object",
              properties: { version: str, base_url: str, time_zone: str, events_epoch: str, currency: currency_prop },
              required: %w[version base_url time_zone events_epoch currency]
            }
          },
          required: %w[user token instance]
        }
      end

      def events_response_schema
        {
          type: "object",
          properties: {
            epoch: str,
            data: { type: "array", items: { "$ref" => "#/components/schemas/DomainEvent" } },
            pagination: {
              type: "object",
              properties: {
                limit: int,
                next_since_id: int,
                has_more: { type: "boolean" }
              },
              required: %w[limit next_since_id has_more]
            }
          },
          required: %w[epoch data pagination]
        }
      end

      def contact_schema
        {
          type: "object",
          properties: {
            "id" => int, "external_id" => opt_str, "first_name" => str, "last_name" => opt_str,
            "email" => opt_str, "phone" => opt_str, "title" => opt_str, "notes" => opt_str,
            "company_id" => opt_int, "owner_id" => opt_int, "custom" => custom_fields_object_schema("Contact"),
            "tags" => tags_prop, "archived_at" => opt_dt, "created_at" => dt,
            "updated_at" => dt, "last_activity_at" => opt_dt, "url" => url_prop
          },
          required: %w[id first_name custom tags created_at updated_at]
        }
      end

      def contact_input_schema
        {
          type: "object",
          properties: {
            "first_name" => str, "last_name" => opt_str, "email" => opt_str, "phone" => opt_str,
            "title" => opt_str, "notes" => opt_str, "company_id" => opt_int, "owner_id" => opt_int,
            "external_id" => opt_str, "custom" => custom_fields_object_schema("Contact"), "tags" => tags_prop
          }
        }
      end

      def company_schema
        {
          type: "object",
          properties: {
            "id" => int, "external_id" => opt_str, "name" => str, "website" => opt_str,
            "phone" => opt_str, "address" => opt_str, "notes" => opt_str, "owner_id" => opt_int,
            "custom" => custom_fields_object_schema("Company"), "tags" => tags_prop,
            "archived_at" => opt_dt, "created_at" => dt, "updated_at" => dt,
            "last_activity_at" => opt_dt, "url" => url_prop
          },
          required: %w[id name custom tags created_at updated_at]
        }
      end

      def company_input_schema
        {
          type: "object",
          properties: {
            "name" => str, "website" => opt_str, "phone" => opt_str, "address" => opt_str,
            "notes" => opt_str, "owner_id" => opt_int, "external_id" => opt_str,
            "custom" => custom_fields_object_schema("Company"), "tags" => tags_prop
          }
        }
      end

      def deal_schema
        {
          type: "object",
          properties: {
            "id" => int, "external_id" => opt_str, "name" => str, "contact_id" => opt_int,
            "company_id" => opt_int, "value" => str, "owner_id" => int, "pipeline_id" => int,
            "stage_id" => int, "stage_key" => str, "expected_close_on" => opt_date,
            "status" => { type: "string", enum: Deal::STATUSES }, "closed_at" => opt_dt,
            "lost_reason" => opt_str, "custom" => custom_fields_object_schema("Deal"),
            "tags" => tags_prop, "archived_at" => opt_dt, "created_at" => dt,
            "updated_at" => dt, "last_activity_at" => opt_dt,
            "stage_changes" => { type: "array", items: { type: "object" } },
            "url" => url_prop
          },
          required: %w[id name value owner_id pipeline_id stage_id stage_key status custom tags created_at updated_at]
        }
      end

      def deal_input_schema
        {
          type: "object",
          properties: {
            "name" => str, "contact_id" => opt_int, "company_id" => opt_int,
            "value" => { type: [ "number", "string", "null" ] }, "owner_id" => opt_int,
            "pipeline_id" => opt_int, "pipeline_key" => opt_str, "stage_id" => opt_int,
            "stage_key" => opt_str, "expected_close_on" => opt_date, "external_id" => opt_str,
            "custom" => custom_fields_object_schema("Deal"), "tags" => tags_prop
          }
        }
      end

      def task_schema
        {
          type: "object",
          properties: {
            "id" => int, "title" => str, "due_on" => { type: "string", format: "date" },
            "due_time" => { type: [ "string", "null" ], pattern: "^([01]\\d|2[0-3]):[0-5]\\d$" },
            "notes" => opt_str,
            "owner_id" => int, "subject_type" => opt_str, "subject_id" => opt_int,
            "schedule_run_id" => opt_int, "template_key" => opt_str,
            "completed_at" => opt_dt, "created_at" => dt, "updated_at" => dt, "url" => url_prop
          },
          required: %w[id title due_on owner_id created_at updated_at]
        }
      end

      def task_input_schema
        {
          type: "object",
          properties: {
            "title" => str, "due_on" => { type: "string", format: "date" },
            "due_time" => { type: [ "string", "null" ], pattern: "^([01]\\d|2[0-3]):[0-5]\\d$" },
            "notes" => opt_str,
            "owner_id" => opt_int, "subject_type" => opt_str, "subject_id" => opt_int
          }
        }
      end

      def activity_schema
        {
          type: "object",
          properties: {
            "id" => int, "subject_type" => str, "subject_id" => int,
            "kind" => { type: "string", enum: Activity::KINDS }, "body" => str,
            "occurred_at" => dt, "user_id" => opt_int, "agent_name" => opt_str,
            "system_entry" => { type: "boolean" }, "pinned_at" => opt_dt,
            "created_at" => dt, "updated_at" => dt, "url" => url_prop
          },
          required: %w[id subject_type subject_id kind body occurred_at system_entry created_at updated_at]
        }
      end

      def activity_input_schema
        {
          type: "object",
          properties: {
            "subject_type" => str, "subject_id" => int,
            "kind" => { type: "string", enum: Activity::KINDS },
            "body" => str, "occurred_at" => opt_dt
          }
        }
      end

      def domain_event_schema
        {
          type: "object",
          properties: {
            "id" => int, "event_type" => str, "subject_type" => str, "subject_id" => int,
            "actor_id" => opt_int, "agent_name" => opt_str, "payload" => { type: "object" },
            "occurred_at" => dt, "created_at" => dt, "url" => url_prop
          },
          required: %w[id event_type subject_type subject_id payload occurred_at created_at]
        }
      end

      def search_result_schema
        {
          type: "object",
          properties: {
            "record_type" => { type: "string", enum: %w[Contact Company Deal Activity Task] },
            "record_id" => int,
            "title" => str,
            "summary" => str,
            "matched_in" => {
              type: [ "object", "null" ],
              properties: { "field" => str, "value" => str },
              required: %w[field value]
            },
            "snippet" => str,
            "archived" => { type: "boolean" },
            "subject_type" => opt_str,
            "subject_id" => opt_int,
            "path" => str,
            "url" => url_prop,
            "due_on" => opt_date,
            "done" => { type: "boolean" },
            "subject_name" => opt_str
          },
          required: %w[record_type record_id title summary snippet archived]
        }
      end

      def custom_fields_object_schema(record_type)
        fields = CustomField.for_record_type(record_type).active.ordered.to_a
        properties = fields.each_with_object({}) do |field, acc|
          acc[field.key] = Rapport::Mcp::SchemaBuilder.field_schema(field)
        end
        { type: "object", properties: properties, additionalProperties: false }
      end
    end
  end
end
