module Rapport
  class CLI
    # Names for the ids in a list row (a deal's contact and stage, a contact's
    # company, a task's owner), so local and remote lists print the same lines.
    module ListNames
      module_function

      def for(cli)
        cli.remote? ? Remote.new(cli.remote_client) : Local.new
      end

      class Local
        def company(id) = id && (@companies ||= Company.pluck(:id, :name).to_h)[id]
        def stage(id) = id && (@stages ||= Stage.pluck(:id, :name).to_h)[id]
        def user(id) = id && (@users ||= User.pluck(:id, :name).to_h)[id]

        def contact(id)
          return nil unless id

          @contacts ||= Contact.pluck(:id, :first_name, :last_name).to_h { |cid, fn, ln| [ cid, [ fn, ln ].compact_blank.join(" ") ] }
          @contacts[id]
        end
      end

      # One request per distinct record, and one for the schema (stages and
      # members); a record the server will not show keeps its id.
      class Remote
        def initialize(client)
          @client = client
          @cache = Hash.new { |h, k| h[k] = {} }
        end

        def company(id) = id && fetch("companies", id) { |r| r["name"] }
        def contact(id) = id && fetch("contacts", id) { |r| [ r["first_name"], r["last_name"] ].map(&:to_s).reject(&:empty?).join(" ") }
        def stage(id) = id && (stages[id] || "stage##{id}")
        def user(id) = id && (users[id] || "user##{id}")

        private
          def fetch(type, id)
            @cache[type].fetch(id) do
              @cache[type][id] = begin
                yield(@client.get("/api/v1/#{type}/#{id}")["data"] || {})
              rescue RemoteClient::NotFoundError
                "#{type == 'companies' ? 'company' : 'contact'}##{id}"
              end
            end
          end

          def schema
            @schema ||= @client.get("/api/v1/schema")
          end

          def stages
            @stages ||= Array(schema["pipelines"]).flat_map { |p| Array(p["stages"]) }.to_h { |s| [ s["id"], s["name"] ] }
          end

          def users
            @users ||= Array(schema["users"]).to_h { |u| [ u["id"], u["name"] ] }
          end
      end
    end
  end
end
