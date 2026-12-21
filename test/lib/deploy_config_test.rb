require "test_helper"
require "yaml"

# Docker is not run in CI; this keeps compose.yml, .env.example and the guide
# naming the same settings.
class DeployConfigTest < ActiveSupport::TestCase
  def compose
    YAML.safe_load(Rails.root.join("compose.yml").read)
  end

  def compose_variables
    Rails.root.join("compose.yml").read.scan(/\$\{([A-Z_]+)/).flatten.uniq.sort
  end

  def env_example
    Rails.root.join(".env.example").read.lines.grep(/\A[A-Z_]+=/).to_h { |line| line.chomp.split("=", 2) }
  end

  test "compose.yml parses: one app service on localhost only, a volume at /data, a health check" do
    app = compose.fetch("services").fetch("rapport")
    assert_equal [ "127.0.0.1:${RAPPORT_PORT:-3000}:80" ], app["ports"]
    assert_equal [ "rapport-data:/data" ], app["volumes"]
    assert_includes app.dig("healthcheck", "test").join(" "), "http://localhost/up"
    assert_equal "unless-stopped", app["restart"]
    assert_equal [ "tunnel" ], compose.dig("services", "cloudflared", "profiles")
    assert compose.fetch("volumes").key?("rapport-data")
  end

  test ".env.example names exactly the variables compose.yml reads" do
    assert_equal compose_variables, env_example.keys.sort
    assert_equal "", env_example["SECRET_KEY_BASE"], "no secret is shipped"
  end

  test "the deployment guide names every variable" do
    guide = Rails.root.join("docs/DEPLOY.md").read
    compose_variables.each { |name| assert_includes guide, name }
    assert_match(/client_max_body_size 100m;/, guide)
    assert_includes guide, "/calendar/*"
  end

  test "the image keeps its data under /data and its secrets out" do
    dockerfile = Rails.root.join("Dockerfile").read
    assert_includes dockerfile, 'RAPPORT_DATA="/data"'
    assert_includes dockerfile, 'SOLID_QUEUE_IN_PUMA="1"'
    assert_includes dockerfile, 'RAPPORT_LOCAL="1"', "bin/rapport in the container works on /data even with RAPPORT_URL set"
    refute_includes dockerfile, "RAILS_MASTER_KEY"
    ignored = Rails.root.join(".dockerignore").read
    assert_includes ignored, "/.env*"
    assert_includes ignored, "/config/*.key"
    refute Rails.root.join("config/credentials.yml.enc").exist?
  end
end
