require "test_helper"

module Api
  module V1
    class OpenapiContractTest < ActionDispatch::IntegrationTest
      BODY_OPERATIONS = [
        [ "post", "/api/v1/contacts" ],
        [ "post", "/api/v1/contacts/upsert" ],
        [ "patch", "/api/v1/contacts/{id}" ],
        [ "put", "/api/v1/contacts/{id}" ],
        [ "post", "/api/v1/contacts/{contact_id}/files" ],
        [ "post", "/api/v1/companies" ],
        [ "post", "/api/v1/companies/upsert" ],
        [ "patch", "/api/v1/companies/{id}" ],
        [ "put", "/api/v1/companies/{id}" ],
        [ "post", "/api/v1/companies/{company_id}/files" ],
        [ "post", "/api/v1/deals" ],
        [ "post", "/api/v1/deals/upsert" ],
        [ "patch", "/api/v1/deals/{id}" ],
        [ "put", "/api/v1/deals/{id}" ],
        [ "post", "/api/v1/deals/{id}/move" ],
        [ "post", "/api/v1/deals/{id}/lose" ],
        [ "post", "/api/v1/deals/{deal_id}/files" ],
        [ "post", "/api/v1/tasks" ],
        [ "patch", "/api/v1/tasks/{id}" ],
        [ "put", "/api/v1/tasks/{id}" ],
        [ "post", "/api/v1/tasks/{id}/reschedule" ],
        [ "post", "/api/v1/activities" ],
        [ "patch", "/api/v1/activities/{id}" ],
        [ "put", "/api/v1/activities/{id}" ],
        [ "post", "/api/v1/templates/{id}/render" ],
        [ "post", "/api/v1/schedules/{id}/start" ],
        [ "post", "/api/v1/bulk" ]
      ].freeze

      setup do
        @user = users(:owner)
        @token = ApiToken.generate_for!(user: @user, name: "Contract Token", access_level: "read_write")
        @auth_headers = { "Authorization" => "Bearer #{@token.plaintext_token}" }
        @json_headers = @auth_headers.merge("Content-Type" => "application/json")
      end

      test "served OpenAPI documents requestBody, upsert 201, real types, and error codes" do
        get "/api/v1/openapi.json", headers: @auth_headers
        assert_response :success
        doc = response.parsed_body

        assert doc.dig("paths", "/api/v1/events", "get")
        assert doc.dig("components", "schemas", "DomainEvent")

        BODY_OPERATIONS.each do |method, path|
          op = doc.dig("paths", path, method)
          assert op, "Missing operation #{method.upcase} #{path} in OpenAPI"
          assert op["requestBody"].is_a?(Hash) && op["requestBody"]["content"].is_a?(Hash),
            "Expected #{method.upcase} #{path} to document requestBody schema"
        end

        %w[/api/v1/contacts/upsert /api/v1/companies/upsert /api/v1/deals/upsert].each do |path|
          responses = doc.dig("paths", path, "post", "responses")
          %w[200 201].each do |code|
            schema = responses.dig(code, "content", "application/json", "schema")
            assert schema, "Expected #{path} to document #{code} response schema"
            props = resolve_schema(doc, schema)["properties"]
            assert props.key?("action"), "Expected #{path} #{code} to include `action`"
            assert props.key?("data"), "Expected #{path} #{code} to include `data`"
          end
        end

        %w[Contact Company Deal Task Activity].each do |name|
          props = doc.dig("components", "schemas", name, "properties")
          assert_equal "integer", props.dig("id", "type"), "Expected #{name}.id to have type integer"
          props.each do |prop_name, prop_schema|
            type = prop_schema["type"]
            refute_equal %w[string integer number array null], type,
              "Expected #{name}.#{prop_name} to have its real type, not a catch-all union"
          end
        end

        create_responses = doc.dig("paths", "/api/v1/contacts", "post", "responses")
        %w[400 409 413 422 429].each do |code|
          assert create_responses.key?(code), "Expected POST /api/v1/contacts to document #{code}"
        end

        %w[/api/v1/contacts/{id} /api/v1/companies/{id}].each do |path|
          assert doc.dig("paths", path, "get", "responses", "410"),
            "Expected GET #{path} to document 410 for merged records"
        end
      end

      test "every operation in the served OpenAPI matches a real request and response" do
        get "/api/v1/openapi.json", headers: @auth_headers
        assert_response :success
        doc = response.parsed_body

        env = build_contract_fixtures
        exercised = []

        doc.fetch("paths").each do |path_template, methods|
          methods.each do |http_method, operation|
            spec = request_for(http_method, path_template, env)
            assert spec, "Contract test missing request builder for #{http_method.upcase} #{path_template}"

            send_contract_request(http_method, spec)

            status_key = response.status.to_s
            resp_spec = operation.dig("responses", status_key)
            assert resp_spec,
              "#{http_method.upcase} #{path_template} returned undocumented status #{status_key}: #{response.body[0, 200]}"

            json_schema = resp_spec.dig("content", "application/json", "schema")
            if json_schema
              assert_includes response.media_type, "application/json",
                "#{http_method.upcase} #{path_template} expected application/json"
              errors = validate_against_schema(doc, json_schema, response.parsed_body, "#{http_method.upcase} #{path_template}")
              assert_empty errors, "Schema mismatch for #{http_method.upcase} #{path_template}:\n#{errors.join("\n")}"
            end

            exercised << "#{http_method.upcase} #{path_template}"
          end
        end

        total_ops = doc.fetch("paths").values.sum(&:size)
        assert_equal total_ops, exercised.size
      end

      private
        def build_contract_fixtures
          pipeline = pipelines(:default)
          stages = pipeline.stages.order(:position).to_a
          company = companies(:northstar)
          contact = contacts(:jordan)
          deal = Deal.create!(name: "Contract Deal", value: 1200, owner: @user, pipeline: pipeline, stage: stages.first, contact: contact, company: company)
          task = Task.create!(title: "Contract Task", due_on: Date.current + 3, owner: @user, subject: deal)
          activity = contact.activities.create!(kind: "note", body: "Contract note", user: @user)
          template = MessageTemplate.create!(key: "contract_tpl", name: "Contract Template", kind: "email", subject: "Hi {{contact.first_name}}", body: "Hello")
          schedule = TaskSchedule.create!(key: "contract_sched", name: "Contract Schedule", start_trigger: "manual", steps: [ { "title" => "Step 1", "day" => 1 } ])
          saved_view = SavedView.visible_to(@user).first || SavedView.create!(record_type: "Contact", key: "contract_view", name: "Contract View", shared: true, created_by: @user)

          contact_file = attach_sample_file(contact, "contact.txt")
          company_file = attach_sample_file(company, "company.txt")
          deal_file = attach_sample_file(deal, "deal.txt")

          {
            pipeline: pipeline,
            stage: stages.first,
            next_stage: stages[1] || stages.first,
            company: company,
            contact: contact,
            deal: deal,
            task: task,
            activity: activity,
            template: template,
            schedule: schedule,
            saved_view: saved_view,
            contact_file: contact_file,
            company_file: company_file,
            deal_file: deal_file,
            schedule_run_id: nil
          }
        end

        def attach_sample_file(record, filename)
          record.reload
          record.files.attach(io: StringIO.new("hello #{filename}"), filename: filename, content_type: "text/plain")
          record.files.attachments.order(:id).last
        end

        def send_contract_request(http_method, spec)
          if spec[:multipart]
            public_send(http_method, spec[:path], params: spec[:params], headers: @auth_headers)
          elsif spec[:body]
            public_send(http_method, spec[:path], params: JSON.generate(spec[:body]), headers: @json_headers)
          else
            public_send(http_method, spec[:path], params: spec[:query] || {}, headers: @auth_headers)
          end
        end

        def request_for(method, path, env)
          case [ method, path ]
          when [ "get", "/api/v1/me" ], [ "get", "/api/v1/schema" ], [ "get", "/api/v1/openapi.json" ],
               [ "get", "/api/v1/skill.md" ], [ "get", "/api/v1/contacts" ], [ "get", "/api/v1/companies" ],
               [ "get", "/api/v1/deals" ], [ "get", "/api/v1/tasks" ], [ "get", "/api/v1/activities" ],
               [ "get", "/api/v1/today" ], [ "get", "/api/v1/reports/summary" ], [ "get", "/api/v1/saved_views" ],
               [ "get", "/api/v1/templates" ], [ "get", "/api/v1/schedules" ], [ "get", "/api/v1/events" ]
            { path: path }
          when [ "get", "/api/v1/search" ]
            { path: path, query: { q: "Jordan" } }
          when [ "post", "/api/v1/contacts" ]
            { path: path, body: { first_name: "New", last_name: "Contact" } }
          when [ "post", "/api/v1/contacts/upsert" ]
            { path: path, body: { first_name: "Upsert", last_name: "Contact", email: "upsert-contract-#{SecureRandom.hex(4)}@example.com" } }
          when [ "get", "/api/v1/contacts/{id}" ]
            { path: "/api/v1/contacts/#{env[:contact].id}" }
          when [ "patch", "/api/v1/contacts/{id}" ], [ "put", "/api/v1/contacts/{id}" ]
            { path: "/api/v1/contacts/#{env[:contact].id}", body: { title: "VP" } }
          when [ "post", "/api/v1/contacts/{id}/archive" ]
            { path: "/api/v1/contacts/#{env[:contact].id}/archive" }
          when [ "post", "/api/v1/contacts/{id}/restore" ]
            { path: "/api/v1/contacts/#{env[:contact].id}/restore" }
          when [ "get", "/api/v1/contacts/{contact_id}/files" ]
            { path: "/api/v1/contacts/#{env[:contact].id}/files" }
          when [ "post", "/api/v1/contacts/{contact_id}/files" ]
            { path: "/api/v1/contacts/#{env[:contact].id}/files", multipart: true, params: { file: uploaded_file("up1.txt") } }
          when [ "get", "/api/v1/contacts/{contact_id}/files/{id}" ]
            { path: "/api/v1/contacts/#{env[:contact].id}/files/#{env[:contact_file].id}" }
          when [ "delete", "/api/v1/contacts/{contact_id}/files/{id}" ]
            f = attach_sample_file(env[:contact], "del1.txt")
            { path: "/api/v1/contacts/#{env[:contact].id}/files/#{f.id}" }
          when [ "post", "/api/v1/companies" ]
            { path: path, body: { name: "Contract Co" } }
          when [ "post", "/api/v1/companies/upsert" ]
            { path: path, body: { name: "Upsert Co #{SecureRandom.hex(4)}" } }
          when [ "get", "/api/v1/companies/{id}" ]
            { path: "/api/v1/companies/#{env[:company].id}" }
          when [ "patch", "/api/v1/companies/{id}" ], [ "put", "/api/v1/companies/{id}" ]
            { path: "/api/v1/companies/#{env[:company].id}", body: { notes: "Updated" } }
          when [ "post", "/api/v1/companies/{id}/archive" ]
            { path: "/api/v1/companies/#{env[:company].id}/archive" }
          when [ "post", "/api/v1/companies/{id}/restore" ]
            { path: "/api/v1/companies/#{env[:company].id}/restore" }
          when [ "get", "/api/v1/companies/{id}/timeline" ]
            { path: "/api/v1/companies/#{env[:company].id}/timeline" }
          when [ "get", "/api/v1/companies/{company_id}/files" ]
            { path: "/api/v1/companies/#{env[:company].id}/files" }
          when [ "post", "/api/v1/companies/{company_id}/files" ]
            { path: "/api/v1/companies/#{env[:company].id}/files", multipart: true, params: { file: uploaded_file("up2.txt") } }
          when [ "get", "/api/v1/companies/{company_id}/files/{id}" ]
            { path: "/api/v1/companies/#{env[:company].id}/files/#{env[:company_file].id}" }
          when [ "delete", "/api/v1/companies/{company_id}/files/{id}" ]
            f = attach_sample_file(env[:company], "del2.txt")
            { path: "/api/v1/companies/#{env[:company].id}/files/#{f.id}" }
          when [ "post", "/api/v1/deals" ]
            { path: path, body: { name: "New Deal", contact_id: env[:contact].id, value: 500 } }
          when [ "post", "/api/v1/deals/upsert" ]
            { path: path, body: { external_id: "deal-upsert-#{SecureRandom.hex(4)}", name: "Upsert Deal", contact_id: env[:contact].id } }
          when [ "get", "/api/v1/deals/{id}" ]
            { path: "/api/v1/deals/#{env[:deal].id}" }
          when [ "patch", "/api/v1/deals/{id}" ], [ "put", "/api/v1/deals/{id}" ]
            { path: "/api/v1/deals/#{env[:deal].id}", body: { value: 1500 } }
          when [ "post", "/api/v1/deals/{id}/archive" ]
            { path: "/api/v1/deals/#{env[:deal].id}/archive" }
          when [ "post", "/api/v1/deals/{id}/restore" ]
            { path: "/api/v1/deals/#{env[:deal].id}/restore" }
          when [ "post", "/api/v1/deals/{id}/move" ]
            { path: "/api/v1/deals/#{env[:deal].id}/move", body: { stage_key: env[:next_stage].key } }
          when [ "post", "/api/v1/deals/{id}/advance" ]
            d = Deal.create!(name: "Advance Deal", owner: @user, pipeline: env[:pipeline], stage: env[:stage], contact: env[:contact])
            { path: "/api/v1/deals/#{d.id}/advance" }
          when [ "post", "/api/v1/deals/{id}/win" ]
            d = Deal.create!(name: "Win Deal", owner: @user, pipeline: env[:pipeline], stage: env[:stage], contact: env[:contact])
            { path: "/api/v1/deals/#{d.id}/win" }
          when [ "post", "/api/v1/deals/{id}/lose" ]
            d = Deal.create!(name: "Lose Deal", owner: @user, pipeline: env[:pipeline], stage: env[:stage], contact: env[:contact])
            { path: "/api/v1/deals/#{d.id}/lose", body: { reason: "Price" } }
          when [ "post", "/api/v1/deals/{id}/reopen" ]
            d = Deal.create!(name: "Reopen Deal", owner: @user, pipeline: env[:pipeline], stage: env[:stage], contact: env[:contact])
            d.win!(by: @user)
            { path: "/api/v1/deals/#{d.id}/reopen" }
          when [ "get", "/api/v1/deals/{id}/stage_changes" ]
            { path: "/api/v1/deals/#{env[:deal].id}/stage_changes" }
          when [ "get", "/api/v1/deals/{deal_id}/files" ]
            { path: "/api/v1/deals/#{env[:deal].id}/files" }
          when [ "post", "/api/v1/deals/{deal_id}/files" ]
            { path: "/api/v1/deals/#{env[:deal].id}/files", multipart: true, params: { file: uploaded_file("up3.txt") } }
          when [ "get", "/api/v1/deals/{deal_id}/files/{id}" ]
            { path: "/api/v1/deals/#{env[:deal].id}/files/#{env[:deal_file].id}" }
          when [ "delete", "/api/v1/deals/{deal_id}/files/{id}" ]
            f = attach_sample_file(env[:deal], "del3.txt")
            { path: "/api/v1/deals/#{env[:deal].id}/files/#{f.id}" }
          when [ "post", "/api/v1/tasks" ]
            { path: path, body: { title: "New Task", due_on: Date.current.iso8601 } }
          when [ "get", "/api/v1/tasks/{id}" ]
            { path: "/api/v1/tasks/#{env[:task].id}" }
          when [ "patch", "/api/v1/tasks/{id}" ], [ "put", "/api/v1/tasks/{id}" ]
            { path: "/api/v1/tasks/#{env[:task].id}", body: { title: "Updated Task" } }
          when [ "post", "/api/v1/tasks/{id}/complete" ]
            { path: "/api/v1/tasks/#{env[:task].id}/complete" }
          when [ "post", "/api/v1/tasks/{id}/reopen" ]
            { path: "/api/v1/tasks/#{env[:task].id}/reopen" }
          when [ "post", "/api/v1/tasks/{id}/reschedule" ]
            { path: "/api/v1/tasks/#{env[:task].id}/reschedule", body: { due_on: (Date.current + 5).iso8601 } }
          when [ "post", "/api/v1/activities" ]
            { path: path, body: { subject_type: "Contact", subject_id: env[:contact].id, kind: "note", body: "Logged" } }
          when [ "get", "/api/v1/activities/{id}" ]
            { path: "/api/v1/activities/#{env[:activity].id}" }
          when [ "patch", "/api/v1/activities/{id}" ], [ "put", "/api/v1/activities/{id}" ]
            { path: "/api/v1/activities/#{env[:activity].id}", body: { body: "Edited note" } }
          when [ "post", "/api/v1/activities/{id}/pin" ]
            { path: "/api/v1/activities/#{env[:activity].id}/pin" }
          when [ "post", "/api/v1/activities/{id}/unpin" ]
            { path: "/api/v1/activities/#{env[:activity].id}/unpin" }
          when [ "delete", "/api/v1/activities/{id}" ]
            a = env[:contact].activities.create!(kind: "note", body: "Temp", user: @user)
            { path: "/api/v1/activities/#{a.id}" }
          when [ "get", "/api/v1/saved_views/{id}" ]
            { path: "/api/v1/saved_views/#{env[:saved_view].id}" }
          when [ "get", "/api/v1/templates/{id}" ]
            { path: "/api/v1/templates/#{env[:template].key}" }
          when [ "post", "/api/v1/templates/{id}/render" ]
            { path: "/api/v1/templates/#{env[:template].key}/render", body: { subject_type: "contact", subject_id: env[:contact].id } }
          when [ "get", "/api/v1/schedules/{id}" ]
            { path: "/api/v1/schedules/#{env[:schedule].key}" }
          when [ "post", "/api/v1/schedules/{id}/start" ]
            { path: "/api/v1/schedules/#{env[:schedule].key}/start", body: { subject_type: "contact", subject_id: env[:contact].id } }
          when [ "post", "/api/v1/schedule_runs/{id}/stop" ]
            run = env[:schedule].start_for!(contacts(:maya), owner: @user, by: @user)
            { path: "/api/v1/schedule_runs/#{run.id}/stop" }
          when [ "post", "/api/v1/bulk" ]
            { path: path, body: { operations: [ { op: "create", type: "contact", fields: { first_name: "Bulk" } } ] } }
          end
        end

        def uploaded_file(name)
          Rack::Test::UploadedFile.new(StringIO.new("sample"), "text/plain", false, original_filename: name)
        end

        def resolve_schema(doc, schema)
          return schema unless schema.is_a?(Hash) && schema["$ref"]

          parts = schema["$ref"].delete_prefix("#/").split("/")
          doc.dig(*parts) || {}
        end

        def validate_against_schema(doc, raw_schema, value, pointer)
          schema = resolve_schema(doc, raw_schema)
          errors = []

          if schema["type"]
            allowed = Array(schema["type"])
            unless allowed.any? { |t| matches_type?(t, value) }
              return [ "#{pointer}: expected #{allowed.join('|')}, got #{value.class} (#{value.inspect})" ]
            end
          end

          if schema["enum"] && !schema["enum"].include?(value)
            errors << "#{pointer}: #{value.inspect} not in enum #{schema['enum'].inspect}"
          end

          if value.is_a?(Hash)
            Array(schema["required"]).each do |req|
              errors << "#{pointer}: missing required property #{req.inspect}" unless value.key?(req)
            end
            if schema["properties"].is_a?(Hash)
              value.each do |k, v|
                if schema["properties"].key?(k)
                  errors.concat(validate_against_schema(doc, schema["properties"][k], v, "#{pointer}.#{k}"))
                elsif schema["additionalProperties"] == false
                  errors << "#{pointer}: unexpected property #{k.inspect}"
                end
              end
            end
          elsif value.is_a?(Array) && schema["items"]
            value.each_with_index do |item, idx|
              errors.concat(validate_against_schema(doc, schema["items"], item, "#{pointer}[#{idx}]"))
            end
          end

          errors
        end

        def matches_type?(type, value)
          case type
          when "null" then value.nil?
          when "string" then value.is_a?(String)
          when "integer" then value.is_a?(Integer)
          when "number" then value.is_a?(Numeric)
          when "boolean" then value == true || value == false
          when "array" then value.is_a?(Array)
          when "object" then value.is_a?(Hash)
          else true
          end
        end
    end
  end
end
