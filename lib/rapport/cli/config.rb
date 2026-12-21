require "fileutils"
require "uri"

module Rapport
  class CLI
    # Zero-dependency TOML profile store for ~/.config/rapport/config.toml
    # (overrideable via RAPPORT_CONFIG). Enforces token-origin pinning so a
    # saved bearer token is never sent to a different scheme/host/port.
    class Config
      class OriginMismatchError < StandardError; end

      DEFAULT_PROFILE = "default"

      def self.default_path(env = ENV)
        return env["RAPPORT_CONFIG"] if env["RAPPORT_CONFIG"] && !env["RAPPORT_CONFIG"].empty?

        xdg = env["XDG_CONFIG_HOME"]
        base = (xdg && !xdg.empty?) ? xdg : File.join(Dir.home, ".config")
        File.join(base, "rapport", "config.toml")
      end

      def self.normalize_origin(raw_url)
        uri = URI.parse(raw_url.to_s.strip)
        return nil unless uri.is_a?(URI::HTTP) && uri.host && !uri.host.empty?

        scheme = uri.scheme.downcase
        host = uri.host.downcase
        port = uri.port || (scheme == "https" ? 443 : 80)
        "#{scheme}://#{host}:#{port}"
      rescue URI::InvalidURIError
        nil
      end

      attr_reader :path

      def initialize(path: nil, env: ENV)
        @env = env
        @path = path || self.class.default_path(env)
      end

      def load_profiles
        return {} unless File.file?(@path)

        profiles = {}
        current = DEFAULT_PROFILE
        File.readlines(@path, chomp: true).each do |line|
          stripped = line.strip
          next if stripped.empty? || stripped.start_with?("#")

          if (m = stripped.match(/\A\[([^\]]+)\]\z/))
            section = m[1].strip
            current = section.sub(/\Aprofiles\./, "")
            profiles[current] ||= {}
          elsif (m = stripped.match(/\A([A-Za-z0-9_-]+)\s*=\s*(.+)\z/))
            key = m[1]
            val = unquote_toml(m[2].strip)
            profiles[current] ||= {}
            profiles[current][key] = val
          end
        end
        profiles
      rescue Errno::ENOENT, Errno::EACCES
        {}
      end

      def save_profile(profile_name, url:, token:)
        name = normalize_profile_name(profile_name)
        profiles = load_profiles
        profiles[name] = {
          "url" => url.to_s.strip.sub(%r{/+\z}, ""),
          "token" => token.to_s.strip
        }
        write_profiles(profiles)
      end

      def delete_profile(profile_name)
        name = normalize_profile_name(profile_name)
        profiles = load_profiles
        removed = profiles.delete(name)
        write_profiles(profiles) if removed
        !removed.nil?
      end

      def active_profile_name
        raw = @env["RAPPORT_PROFILE"].to_s.strip
        raw.empty? ? DEFAULT_PROFILE : raw
      end

      # RAPPORT_LOCAL=1 (the Docker image sets it): always the local data folder.
      def local_forced?
        %w[1 true yes on].include?(@env["RAPPORT_LOCAL"].to_s.strip.downcase)
      end

      # Resolves { url:, token:, profile: } for remote mode, or nil for local mode.
      # Raises OriginMismatchError if RAPPORT_URL points to a different origin than
      # the saved profile's URL without an explicit RAPPORT_TOKEN.
      def resolve_remote(profile: nil)
        return nil if local_forced?

        profile_name = normalize_profile_name(profile || active_profile_name)
        saved = load_profiles[profile_name] || {}
        env_url = @env["RAPPORT_URL"].to_s.strip
        env_token = @env["RAPPORT_TOKEN"].to_s.strip

        url = env_url.empty? ? saved["url"].to_s.strip : env_url
        return nil if url.empty?
        # A server sets RAPPORT_URL for its own links (Docker, a tunnel); with
        # no token and no saved login it never means "go remote".
        return nil if env_token.empty? && saved["token"].to_s.strip.empty?

        token = if !env_token.empty?
          env_token
        elsif saved["token"] && !saved["token"].empty?
          saved_origin = self.class.normalize_origin(saved["url"])
          target_origin = self.class.normalize_origin(url)
          if saved_origin && target_origin && saved_origin != target_origin
            raise OriginMismatchError,
              "Refusing to send saved token for #{saved_origin} to different origin #{target_origin}. " \
              "Set RAPPORT_TOKEN explicitly or run `bin/rapport login --url #{url}`."
          end
          saved["token"]
        else
          ""
        end

        {
          url: url.sub(%r{/+\z}, ""),
          token: token,
          profile: profile_name
        }
      end

      private
        def normalize_profile_name(name)
          s = name.to_s.strip
          s.empty? ? DEFAULT_PROFILE : s
        end

        def write_profiles(profiles)
          dir = File.dirname(@path)
          FileUtils.mkdir_p(dir, mode: 0o700)
          lines = [ "# rapport CLI configuration" ]
          profiles.keys.sort.each do |name|
            data = profiles[name]
            lines << ""
            lines << "[#{name}]"
            lines << "url = #{quote_toml(data['url'])}" if data["url"]
            lines << "token = #{quote_toml(data['token'])}" if data["token"]
          end
          # Written to a file that is 0600 from its first byte, then moved
          # into place, so the token is never readable by others.
          tmp = "#{@path}.#{Process.pid}.tmp"
          File.open(tmp, File::WRONLY | File::CREAT | File::TRUNC | File::EXCL, 0o600) do |f|
            f.write(lines.join("\n") + "\n")
          end
          File.rename(tmp, @path)
        ensure
          File.unlink(tmp) if tmp && File.exist?(tmp)
        end

        def quote_toml(value)
          escaped = value.to_s.gsub("\\", "\\\\\\\\").gsub('"', '\\"')
          "\"#{escaped}\""
        end

        def unquote_toml(raw)
          if raw.start_with?('"') && raw.end_with?('"') && raw.length >= 2
            raw[1..-2].gsub('\\"', '"').gsub("\\\\", "\\")
          elsif raw.start_with?("'") && raw.end_with?("'") && raw.length >= 2
            raw[1..-2]
          else
            raw
          end
        end
    end
  end
end
