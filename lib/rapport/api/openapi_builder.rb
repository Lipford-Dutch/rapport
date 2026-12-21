module Rapport
  module Api
    # Builds a dynamic OpenAPI 3.1.0 document for /api/v1 tailored to this
    # instance's installed custom fields, pipelines, and stages.
    module OpenapiBuilder
      module_function

      def build(base_url:)
        {
          openapi: "3.1.0",
          info: {
            title: "rapport CRM API",
            version: Rapport::VERSION,
            description: "REST/JSON API v1 for rapport CRM. Errors follow RFC 9457 (application/problem+json). List endpoints use opaque Base64 keyset cursor pagination. Mutating endpoints support Idempotency-Key. JSON request bodies are capped at 1 MiB."
          },
          servers: [ { url: base_url } ],
          security: [ { bearerAuth: [] } ],
          paths: build_paths,
          components: {
            securitySchemes: {
              bearerAuth: {
                type: "http",
                scheme: "bearer",
                bearerFormat: "rap_token",
                description: "Personal API token created in Settings -> API & Agents or `bin/rapport token create`."
              }
            },
            schemas: OpenapiSchemas.build
          }
        }
      end

      def build_paths
        {
          "/api/v1/me" => { "get" => op("Current user and token", "Meta", resp_ref("MeResponse")) },
          "/api/v1/schema" => { "get" => op("Workspace schema (custom fields, pipelines, views, templates, schedules)", "Meta", resp_ref("SchemaResponse")) },
          "/api/v1/openapi.json" => { "get" => op("OpenAPI 3.1 specification", "Meta", { "200" => { description: "OpenAPI 3.1 JSON document" } }) },
          "/api/v1/skill.md" => { "get" => op("Dynamic Markdown agent skill guide for this instance", "Meta", { "200" => { description: "Markdown skill guide" } }) },

          "/api/v1/contacts" => {
            "get" => op("List contacts", "Contacts", list_response("Contact"), params: list_params(view: true)),
            "post" => op("Create a contact", "Contacts", item_response("Contact", status: "201"), body: json_body("ContactInput"), mutating: true)
          },
          "/api/v1/contacts/upsert" => {
            "post" => op("Upsert a contact by external_id or email", "Contacts", upsert_response("Contact"), body: json_body("ContactInput"), mutating: true)
          },
          "/api/v1/contacts/{id}" => {
            "get" => op("Show a contact", "Contacts", item_response("Contact"), params: [ id_param ], mergeable: true),
            "patch" => op("Update a contact", "Contacts", item_response("Contact"), params: [ id_param ], body: json_body("ContactInput"), mutating: true, mergeable: true),
            "put" => op("Update a contact", "Contacts", item_response("Contact"), params: [ id_param ], body: json_body("ContactInput"), mutating: true, mergeable: true)
          },
          "/api/v1/contacts/{id}/archive" => {
            "post" => op("Archive a contact", "Contacts", item_response("Contact"), params: [ id_param ], mutating: true)
          },
          "/api/v1/contacts/{id}/restore" => {
            "post" => op("Restore an archived contact", "Contacts", item_response("Contact"), params: [ id_param ], mutating: true)
          },
          "/api/v1/contacts/{contact_id}/files" => files_collection_ops("contact_id"),
          "/api/v1/contacts/{contact_id}/files/{id}" => files_member_ops("contact_id"),

          "/api/v1/companies" => {
            "get" => op("List companies", "Companies", list_response("Company"), params: list_params(view: true)),
            "post" => op("Create a company", "Companies", item_response("Company", status: "201"), body: json_body("CompanyInput"), mutating: true)
          },
          "/api/v1/companies/upsert" => {
            "post" => op("Upsert a company by external_id, website, or name", "Companies", upsert_response("Company"), body: json_body("CompanyInput"), mutating: true)
          },
          "/api/v1/companies/{id}" => {
            "get" => op("Show a company", "Companies", item_response("Company"), params: [ id_param ], mergeable: true),
            "patch" => op("Update a company", "Companies", item_response("Company"), params: [ id_param ], body: json_body("CompanyInput"), mutating: true, mergeable: true),
            "put" => op("Update a company", "Companies", item_response("Company"), params: [ id_param ], body: json_body("CompanyInput"), mutating: true, mergeable: true)
          },
          "/api/v1/companies/{id}/archive" => {
            "post" => op("Archive a company", "Companies", item_response("Company"), params: [ id_param ], mutating: true)
          },
          "/api/v1/companies/{id}/restore" => {
            "post" => op("Restore an archived company", "Companies", item_response("Company"), params: [ id_param ], mutating: true)
          },
          "/api/v1/companies/{id}/timeline" => {
            "get" => op("Rolled-up company timeline (company, contacts, deals)", "Companies", list_response("Activity"), params: [ id_param ] + cursor_params)
          },
          "/api/v1/companies/{company_id}/files" => files_collection_ops("company_id"),
          "/api/v1/companies/{company_id}/files/{id}" => files_member_ops("company_id"),

          "/api/v1/deals" => {
            "get" => op("List deals", "Deals", list_response("Deal"), params: list_params(view: true, pipeline: true)),
            "post" => op("Create a deal", "Deals", item_response("Deal", status: "201"), body: json_body("DealInput"), mutating: true)
          },
          "/api/v1/deals/upsert" => {
            "post" => op("Upsert a deal by external_id", "Deals", upsert_response("Deal"), body: json_body("DealInput"), mutating: true)
          },
          "/api/v1/deals/{id}" => {
            "get" => op("Show a deal (with stage_changes history)", "Deals", item_response("Deal"), params: [ id_param ]),
            "patch" => op("Update a deal", "Deals", item_response("Deal"), params: [ id_param ], body: json_body("DealInput"), mutating: true),
            "put" => op("Update a deal", "Deals", item_response("Deal"), params: [ id_param ], body: json_body("DealInput"), mutating: true)
          },
          "/api/v1/deals/{id}/archive" => { "post" => op("Archive a deal", "Deals", item_response("Deal"), params: [ id_param ], mutating: true) },
          "/api/v1/deals/{id}/restore" => { "post" => op("Restore an archived deal", "Deals", item_response("Deal"), params: [ id_param ], mutating: true) },
          "/api/v1/deals/{id}/move" => { "post" => op("Move a deal to another stage in its pipeline", "Deals", item_response("Deal"), params: [ id_param ], body: json_body("DealMoveInput"), mutating: true) },
          "/api/v1/deals/{id}/advance" => { "post" => op("Advance a deal to the next visible stage", "Deals", item_response("Deal"), params: [ id_param ], mutating: true) },
          "/api/v1/deals/{id}/win" => { "post" => op("Mark a deal won", "Deals", item_response("Deal"), params: [ id_param ], mutating: true) },
          "/api/v1/deals/{id}/lose" => { "post" => op("Mark a deal lost with a reason", "Deals", item_response("Deal"), params: [ id_param ], body: json_body("DealLoseInput"), mutating: true) },
          "/api/v1/deals/{id}/reopen" => { "post" => op("Reopen a won or lost deal", "Deals", item_response("Deal"), params: [ id_param ], mutating: true) },
          "/api/v1/deals/{id}/stage_changes" => { "get" => op("List a deal's stage change history", "Deals", ok_json, params: [ id_param ]) },
          "/api/v1/deals/{deal_id}/files" => files_collection_ops("deal_id"),
          "/api/v1/deals/{deal_id}/files/{id}" => files_member_ops("deal_id"),

          "/api/v1/tasks" => {
            "get" => op("List tasks", "Tasks", list_response("Task"), params: list_params),
            "post" => op("Create a task", "Tasks", item_response("Task", status: "201"), body: json_body("TaskInput"), mutating: true)
          },
          "/api/v1/tasks/{id}" => {
            "get" => op("Show a task", "Tasks", item_response("Task"), params: [ id_param ]),
            "patch" => op("Update a task", "Tasks", item_response("Task"), params: [ id_param ], body: json_body("TaskInput"), mutating: true),
            "put" => op("Update a task", "Tasks", item_response("Task"), params: [ id_param ], body: json_body("TaskInput"), mutating: true)
          },
          "/api/v1/tasks/{id}/complete" => { "post" => op("Complete a task", "Tasks", item_response("Task"), params: [ id_param ], mutating: true) },
          "/api/v1/tasks/{id}/reopen" => { "post" => op("Reopen a task", "Tasks", item_response("Task"), params: [ id_param ], mutating: true) },
          "/api/v1/tasks/{id}/reschedule" => { "post" => op("Reschedule a task", "Tasks", item_response("Task"), params: [ id_param ], body: json_body("TaskRescheduleInput"), mutating: true) },

          "/api/v1/activities" => {
            "get" => op("List activities", "Activities", list_response("Activity"), params: list_params + [
              query_param("subject_type", "string", "Filter by subject type (contact, company, deal)"),
              query_param("subject_id", "integer", "Filter by subject id")
            ]),
            "post" => op("Log an activity", "Activities", item_response("Activity", status: "201"), body: json_body("ActivityInput"), mutating: true)
          },
          "/api/v1/activities/{id}" => {
            "get" => op("Show an activity", "Activities", item_response("Activity"), params: [ id_param ]),
            "patch" => op("Update a member-written activity", "Activities", item_response("Activity"), params: [ id_param ], body: json_body("ActivityInput"), mutating: true),
            "put" => op("Update a member-written activity", "Activities", item_response("Activity"), params: [ id_param ], body: json_body("ActivityInput"), mutating: true),
            "delete" => op("Delete a member-written activity", "Activities", ok_json, params: [ id_param ], mutating: true)
          },
          "/api/v1/activities/{id}/pin" => { "post" => op("Pin an activity", "Activities", item_response("Activity"), params: [ id_param ], mutating: true) },
          "/api/v1/activities/{id}/unpin" => { "post" => op("Unpin an activity", "Activities", item_response("Activity"), params: [ id_param ], mutating: true) },

          "/api/v1/search" => {
            "get" => op("Full-text search across records", "Workspace", {
              "200" => {
                description: "OK",
                content: {
                  "application/json" => {
                    schema: {
                      type: "object",
                      properties: {
                        data: { type: "array", items: { "$ref" => "#/components/schemas/SearchResult" } },
                        query: { type: "string" }
                      },
                      required: %w[data query]
                    }
                  }
                }
              }
            }, params: [
              query_param("q", "string", "Search query"),
              query_param("limit", "integer", "Max results (default 20, max 50)")
            ])
          },
          "/api/v1/today" => {
            "get" => op("Today command center summary", "Workspace", ok_json, params: [
              query_param("scope", "string", "mine (default) or team")
            ])
          },
          "/api/v1/reports/summary" => {
            "get" => op("Pipeline report summary", "Workspace", ok_json, params: [
              query_param("pipeline", "string", "Pipeline key (defaults to primary)"),
              query_param("range", "string", "30d, 90d, 12m, or all")
            ])
          },

          "/api/v1/saved_views" => { "get" => op("List saved views", "Saved Views", ok_json) },
          "/api/v1/saved_views/{id}" => { "get" => op("Show a saved view by id or key", "Saved Views", ok_json, params: [ id_param ]) },

          "/api/v1/templates" => { "get" => op("List message templates", "Templates", ok_json) },
          "/api/v1/templates/{id}" => { "get" => op("Show a message template by id or key", "Templates", ok_json, params: [ id_param ]) },
          "/api/v1/templates/{id}/render" => { "post" => op("Render a message template for a record", "Templates", resp_ref("TemplateRenderResponse"), params: [ id_param ], body: json_body("TemplateRenderInput")) },

          "/api/v1/schedules" => { "get" => op("List follow-up task schedules", "Schedules", ok_json) },
          "/api/v1/schedules/{id}" => { "get" => op("Show a task schedule by id or key", "Schedules", ok_json, params: [ id_param ]) },
          "/api/v1/schedules/{id}/start" => { "post" => op("Start a task schedule on a deal or contact", "Schedules", ok_json("201"), params: [ id_param ], body: json_body("ScheduleStartInput"), mutating: true) },
          "/api/v1/schedule_runs/{id}/stop" => { "post" => op("Stop a running task schedule", "Schedules", ok_json, params: [ id_param ], mutating: true) },

          "/api/v1/bulk" => { "post" => op("Execute up to 100 operations in one request", "Bulk", ok_json, body: json_body("BulkInput"), mutating: true) },
          "/api/v1/events" => {
            "get" => op("Pull domain events cursor feed", "Events", resp_ref("EventsResponse"), params: [
              query_param("since_id", "integer", "Return events with id strictly greater than since_id"),
              query_param("types", "string", "Comma-separated event types or wildcards (e.g. deal.won,deal.*)"),
              query_param("limit", "integer", "Max events to return (default 50, max 200)")
            ])
          }
        }
      end

      def files_collection_ops(parent_param)
        p = { name: parent_param, in: "path", required: true, schema: { type: "integer" } }
        {
          "get" => op("List attached files", "Files", ok_json, params: [ p ]),
          "post" => op("Upload one or more files (multipart/form-data)", "Files", ok_json("201"), params: [ p ], body: multipart_body("FileUploadInput"), mutating: true)
        }
      end

      def files_member_ops(parent_param)
        p = { name: parent_param, in: "path", required: true, schema: { type: "integer" } }
        {
          "get" => op("Download an attached file", "Files", { "200" => { description: "Binary file download" } }, params: [ p, id_param ]),
          "delete" => op("Delete an attached file", "Files", ok_json, params: [ p, id_param ], mutating: true)
        }
      end

      def op(summary, tag, responses, params: nil, body: nil, mutating: false, mergeable: false)
        result = { summary: summary, tags: [ tag ], responses: responses.merge(error_responses(body: body.present?, mutating: mutating, mergeable: mergeable)) }
        result[:parameters] = params if params.present?
        result[:requestBody] = body if body.present?
        result
      end

      def json_body(schema_name)
        {
          required: true,
          content: {
            "application/json" => {
              schema: { "$ref" => "#/components/schemas/#{schema_name}" }
            }
          }
        }
      end

      def multipart_body(schema_name)
        {
          required: true,
          content: {
            "multipart/form-data" => {
              schema: { "$ref" => "#/components/schemas/#{schema_name}" }
            }
          }
        }
      end

      def item_response(schema_name, status: "200")
        {
          status => {
            description: "Success",
            content: {
              "application/json" => {
                schema: {
                  type: "object",
                  properties: { data: { "$ref" => "#/components/schemas/#{schema_name}" } },
                  required: %w[data]
                }
              }
            }
          }
        }
      end

      def upsert_response(schema_name)
        payload_schema = {
          type: "object",
          properties: {
            action: { type: "string", enum: %w[created updated] },
            data: { "$ref" => "#/components/schemas/#{schema_name}" }
          },
          required: %w[action data]
        }
        {
          "200" => {
            description: "Updated existing record",
            content: { "application/json" => { schema: payload_schema } }
          },
          "201" => {
            description: "Created new record",
            content: { "application/json" => { schema: payload_schema } }
          }
        }
      end

      def list_response(schema_name)
        {
          "200" => {
            description: "Paginated list",
            content: {
              "application/json" => {
                schema: {
                  type: "object",
                  properties: {
                    data: { type: "array", items: { "$ref" => "#/components/schemas/#{schema_name}" } },
                    pagination: {
                      type: "object",
                      properties: {
                        limit: { type: "integer" },
                        next_cursor: { type: [ "string", "null" ] },
                        has_more: { type: "boolean" }
                      },
                      required: %w[limit next_cursor has_more]
                    },
                    notes: { type: "array", items: { type: "string" } }
                  },
                  required: %w[data pagination notes]
                }
              }
            }
          }
        }
      end

      def resp_ref(schema_name)
        {
          "200" => {
            description: "Success",
            content: { "application/json" => { schema: { "$ref" => "#/components/schemas/#{schema_name}" } } }
          }
        }
      end

      def ok_json(status = "200")
        { status => { description: "Success", content: { "application/json" => { schema: { type: "object" } } } } }
      end

      def error_responses(body: false, mutating: false, mergeable: false)
        problem = { content: { "application/problem+json" => { schema: { "$ref" => "#/components/schemas/Problem" } } } }
        errors = {
          "401" => problem.merge(description: "Unauthorized"),
          "404" => problem.merge(description: "Not Found"),
          "422" => problem.merge(description: "Validation Error"),
          "429" => problem.merge(description: "Rate Limit Exceeded")
        }
        errors["400"] = problem.merge(description: "Bad Request") if body || mutating
        errors["403"] = problem.merge(description: "Forbidden (read-only token)") if mutating
        errors["409"] = problem.merge(description: "Conflict (Idempotency-Key request in progress)") if mutating
        errors["410"] = problem.merge(description: "Gone (record was merged into another record)") if mergeable
        errors["413"] = problem.merge(description: "Payload Too Large") if body
        errors
      end

      def id_param
        { name: "id", in: "path", required: true, schema: { type: "string" } }
      end

      def query_param(name, type, description)
        { name: name, in: "query", required: false, description: description, schema: { type: type } }
      end

      def cursor_params
        [
          query_param("limit", "integer", "Max records to return (default 50, max 200)"),
          query_param("cursor", "string", "Opaque Base64 keyset pagination cursor from previous response")
        ]
      end

      def list_params(view: false, pipeline: false)
        params = cursor_params + [ query_param("include_all", "boolean", "Include archived records or completed tasks") ]
        params << query_param("view", "string", "Saved view key") if view
        params << query_param("pipeline", "string", "Pipeline key") if pipeline
        params
      end
    end
  end
end
