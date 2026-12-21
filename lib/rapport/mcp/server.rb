require "mcp"
require_relative "resources"
require_relative "prompts"

module Rapport
  module Mcp
    # Builds and runs the MCP server over the official `mcp` Ruby SDK for both
    # local stdio (`bin/rapport mcp`) and remote Streamable HTTP (`POST /mcp`).
    module Server
      DEFAULT_AGENT = "agent"
      MAX_TEXT_LENGTH = 4_000

      module_function

      def build(actor: nil, agent_name: nil, read_only: false)
        effective_read_only = read_only || actor.nil?
        resolved_actor = actor ? Rapport::Records.resolve_user(actor) : nil

        tools = ReadTools.build(actor: resolved_actor)
        tools += WriteTools.build(actor: resolved_actor, explicit_agent: agent_name) unless effective_read_only

        configuration = MCP::Configuration.new(
          validate_tool_call_arguments: false,
          exception_reporter: ->(error, _ctx) { $stderr.puts("rapport: MCP error: #{error.class}: #{error.message}") }
        )

        MCP::Server.new(
          name: "rapport",
          version: Rapport::VERSION,
          instructions: build_instructions(read_only: effective_read_only, actor: resolved_actor),
          tools: tools,
          resources: Resources.build_static(actor: resolved_actor),
          resource_templates: Resources.build_templates(actor: resolved_actor),
          prompts: Prompts.build(actor: resolved_actor),
          configuration: configuration
        )
      end

      def run_stdio(actor: nil, agent_name: nil, read_only: false, err: $stderr)
        # Held shared for the life of the process: a restore refuses while it
        # runs, since this process keeps the old database file open.
        Rapport::ServerLock.acquire!(warn_to: err, holder: "bin/rapport mcp", strict: true)
        $stdout.sync = true
        server = build(actor: actor, agent_name: agent_name, read_only: read_only)
        transport_error = nil
        previous_reporter = MCP.configuration.exception_reporter
        MCP.configuration.exception_reporter = lambda do |error, context|
          $stderr.puts("rapport: MCP error: #{error.class}: #{error.message}")
          if context.is_a?(Hash) && context[:error] == "stdio frame exceeds limit"
            limit_mb = MCP::Server::Transports::StdioTransport::MAX_LINE_BYTES / (1024 * 1024)
            transport_error = "MCP request exceeds the #{limit_mb} MB line limit"
            err.puts "rapport: #{transport_error}"
          end
        end
        transport = MCP::Server::Transports::StdioTransport.new(server)
        transport.open
        transport_error.nil?
      ensure
        MCP.configuration.exception_reporter = previous_reporter
      end

      def registered_tool_names(read_only: false)
        tools = ReadTools.build
        tools += WriteTools.build(actor: nil, explicit_agent: nil) unless read_only
        tools.map(&:name_value)
      end

      def resolve_agent_name(explicit_agent, server_context)
        explicit = explicit_agent.to_s.strip
        return explicit unless explicit.empty?

        info = server_context.respond_to?(:client_info) ? server_context.client_info : nil
        client_name = info.is_a?(Hash) ? (info[:name] || info["name"]).to_s.strip : ""
        client_name.empty? ? DEFAULT_AGENT : client_name
      end

      def json_response(payload)
        MCP::Tool::Response.new([ { type: "text", text: JSON.pretty_generate(truncate_payload(payload)) } ])
      end

      def truncate_payload(value)
        case value
        when Array
          value.map { |item| truncate_payload(item) }
        when Hash
          truncated = false
          result = {}
          value.each do |k, v|
            if v.is_a?(String) && v.length > MAX_TEXT_LENGTH
              result[k] = v[0, MAX_TEXT_LENGTH]
              truncated = true
            else
              result[k] = truncate_payload(v)
            end
          end
          result[:truncated] = true if truncated
          result
        else
          value
        end
      end

      def error_response(message, code: :error, details: nil)
        payload = {
          error: {
            code: code.to_s,
            message: message.to_s,
            details: details
          }.compact
        }
        MCP::Tool::Response.new([ { type: "text", text: JSON.pretty_generate(payload) } ], error: true)
      end

      def reject_extra!(tool_name, extra)
        return if extra.nil? || extra.empty?

        keys = extra.keys.map(&:to_s).sort
        label = keys.size == 1 ? "Unknown argument" : "Unknown arguments"
        raise Rapport::Records::ValidationError.new("#{label} for #{tool_name}: #{keys.join(', ')}")
      end

      # actor: the member the server acts as. They are checked again on every
      # call, reads included, so a deactivated member is shut out at once.
      def safely(actor = nil)
        prev_token = Current.api_token
        prev_agent = Current.agent_name
        Current.clear_custom_fields_cache
        Current.saved_views_cache = nil
        Rapport::Records.resolve_user(actor) if actor
        yield
      rescue Rapport::Records::Error => e
        details = e.messages.size > 1 ? e.messages : nil
        error_response(e.message, code: e.code, details: details)
      rescue StandardError => e
        $stderr.puts("rapport: MCP tool failure: #{e.class}: #{e.message}")
        error_response("Internal error while executing tool.", code: :internal_error)
      ensure
        Current.clear_custom_fields_cache
        Current.saved_views_cache = nil
        Current.api_token = prev_token
        Current.agent_name = prev_agent
      end

      def build_instructions(read_only:, actor:)
        if read_only
          "rapport CRM MCP server (read-only mode). Write tools are disabled; start with --as <email> (without --read-only) or use a read_write API token to enable writes."
        else
          "rapport CRM MCP server acting as #{actor.name} (#{actor.email_address})."
        end
      end
    end
  end
end
