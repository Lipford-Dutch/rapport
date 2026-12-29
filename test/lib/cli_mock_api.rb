require "json"
require "socket"
require_relative "../test_helpers/cli_test_helper"

# A one-thread HTTP server on a free port standing in for a rapport server,
# for remote-mode CLI tests. The handler returns [status, body] or
# [status, body, content_type]; a String body is sent as it is.
module CliMockApi
  include CliTestHelper

  def run_cli(*argv, env: {}, input: "")
    out, err, code = super(*argv, env: env, input: input)
    [ code, out, err ]
  end

  def with_mock_api_server(handler)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    stop = false

    thread = Thread.new do
      until stop
        ready = IO.select([ server ], nil, nil, 0.1)
        next unless ready

        client = server.accept
        request_line = client.gets
        next unless request_line

        method, full_path, = request_line.split(" ", 3)
        headers = {}
        while (line = client.gets) && line != "\r\n"
          k, v = line.split(":", 2)
          headers[k.downcase] = v.strip
        end
        length = headers["content-length"].to_i
        body = length > 0 ? client.read(length) : ""

        status, resp_body, content_type = handler.call(method, full_path, headers, body)
        text = resp_body.is_a?(String) ? resp_body : JSON.generate(resp_body)
        client.write("HTTP/1.1 #{status} #{status == 200 ? 'OK' : 'Error'}\r\nContent-Type: #{content_type || 'application/json'}\r\n" \
          "Content-Length: #{text.bytesize}\r\nConnection: close\r\n\r\n#{text}")
        client.close
      end
    ensure
      server.close unless server.closed?
    end

    yield "http://127.0.0.1:#{port}"
  ensure
    stop = true
    thread&.join(3)
  end
end
