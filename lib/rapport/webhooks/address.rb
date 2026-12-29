require "ipaddr"
require "resolv"
require "uri"

module Rapport
  module Webhooks
    # Strict SSRF & DNS-pinning guard for outbound webhook targets.
    # Validates scheme/host, resolves DNS, rejects loopback/private/CGNAT/
    # multicast/reserved IPs unless RAPPORT_ALLOW_LOCAL_WEBHOOKS=1 (or the Link
    # connection allows private addresses), rejects link-local, cloud metadata
    # and IPv4-tunnelling IPs always, and returns a pinned IP string for
    # Net::HTTP#ipaddr=.
    module Address
      class InvalidUrl < StandardError; end
      class BlockedAddress < StandardError; end
      # DNS gave no address: often passing, so a webhook delivery retries it.
      # A subclass so callers that treat it as blocked (Link) keep doing so.
      class UnresolvableHost < BlockedAddress; end
      # Refused whether or not local addresses are allowed.
      class NeverAllowed < BlockedAddress; end

      # Refused even when local addresses are allowed: what a cloud machine
      # hands its own credentials out on, and IPv6 ranges that carry an IPv4
      # address inside, which could reach it in disguise.
      ALWAYS_BLOCKED_RANGES = [
        IPAddr.new("169.254.0.0/16"),     # Link-local / cloud metadata (AWS/GCP/Azure)
        IPAddr.new("fe80::/10"),          # Link-local IPv6
        IPAddr.new("100.100.100.200"),    # Alibaba Cloud metadata, inside CGNAT
        IPAddr.new("192.0.0.192"),        # Oracle Cloud metadata
        IPAddr.new("168.63.129.16"),      # Azure platform address, publicly numbered
        IPAddr.new("fd00:ec2::254"),      # AWS metadata over IPv6
        IPAddr.new("fd00:ec2::23"),       # AWS container credentials over IPv6
        IPAddr.new("fd20:ce::254"),       # Google Cloud metadata over IPv6
        IPAddr.new("::/96"),              # IPv4-compatible ::a.b.c.d (but see LOOPBACK_IPV6)
        IPAddr.new("::ffff:0:0:0/96"),    # IPv4-translated ::ffff:0:a.b.c.d
        IPAddr.new("64:ff9b::/96"),       # NAT64, reaches any IPv4 address
        IPAddr.new("64:ff9b:1::/48"),     # Local-use NAT64
        IPAddr.new("192.88.99.0/24"),     # 6to4 relay anycast
        IPAddr.new("2002::/16"),          # 6to4, tunnels to any IPv4 address
        IPAddr.new("2001::/32")           # Teredo, tunnels to any IPv4 address
      ].freeze

      # Inside ::/96, but this machine rather than an IPv4 address in disguise.
      LOOPBACK_IPV6 = IPAddr.new("::1")

      # Refused unless local addresses are allowed.
      BLOCKED_RANGES = [
        IPAddr.new("0.0.0.0/8"),          # "This network"
        IPAddr.new("10.0.0.0/8"),         # RFC 1918 private
        IPAddr.new("100.64.0.0/10"),      # RFC 6598 CGNAT
        IPAddr.new("127.0.0.0/8"),        # Loopback
        IPAddr.new("172.16.0.0/12"),      # RFC 1918 private
        IPAddr.new("192.0.0.0/24"),       # IETF protocol assignments
        IPAddr.new("192.0.2.0/24"),       # TEST-NET-1
        IPAddr.new("192.168.0.0/16"),     # RFC 1918 private
        IPAddr.new("198.18.0.0/15"),      # Benchmarking
        IPAddr.new("198.51.100.0/24"),    # TEST-NET-2
        IPAddr.new("203.0.113.0/24"),     # TEST-NET-3
        IPAddr.new("224.0.0.0/4"),        # Multicast
        IPAddr.new("240.0.0.0/4"),        # Reserved / broadcast
        IPAddr.new("100::/64"),           # Discard-only
        IPAddr.new("fc00::/7"),           # Unique local IPv6
        IPAddr.new("fec0::/10"),          # Site-local IPv6, the old private range
        IPAddr.new("ff00::/8"),           # Multicast IPv6
        IPAddr.new("2001:db8::/32")       # Documentation IPv6
      ].freeze

      ALLOWED_SCHEMES = %w[http https].freeze

      module_function

      # Parses and validates the syntactic structure of a webhook URL.
      def parse!(raw_url)
        str = raw_url.to_s.strip
        raise InvalidUrl, "Webhook URL is required" if str.empty?

        uri = URI.parse(str)
        unless uri.is_a?(URI::HTTP) && ALLOWED_SCHEMES.include?(uri.scheme.to_s.downcase)
          raise InvalidUrl, "Webhook URL must start with http:// or https://"
        end
        if uri.host.to_s.strip.empty?
          raise InvalidUrl, "Webhook URL must include a hostname"
        end
        if uri.userinfo.present?
          raise InvalidUrl, "Webhook URL must not contain credentials"
        end

        uri
      rescue URI::InvalidURIError => e
        raise InvalidUrl, "Invalid webhook URL: #{e.message}"
      end

      # Resolves the URL's host and verifies every resolved IP is public, or
      # local when allow_local is true. Returns [uri, pinned_ip_string].
      def resolve_and_validate!(raw_url, allow_local: Rapport::Settings.allow_local_webhooks?, resolver: nil)
        uri = parse!(raw_url)
        host = uri.host.delete_prefix("[").delete_suffix("]")

        ips = resolve_ips(host, resolver: resolver)
        raise UnresolvableHost, "Could not resolve host #{host}" if ips.empty?

        ips.each do |ip|
          raise NeverAllowed, blocked_message(host, ip) if blocked_ip?(ip, allow_local: true)
        end
        ips.each do |ip|
          raise BlockedAddress, blocked_message(host, ip) if blocked_ip?(ip, allow_local: allow_local)
        end

        # Prefer IPv4 when both exist for predictable socket connectivity.
        pinned = ips.find(&:ipv4?) || ips.first
        [ uri, pinned.to_s ]
      end

      def blocked_message(host, ip)
        "Webhook target #{host} resolves to a blocked address (#{ip})"
      end

      def blocked_ip?(ip, allow_local: false)
        addr = ip.is_a?(IPAddr) ? ip : IPAddr.new(ip.to_s)
        if addr.ipv4_mapped?
          return blocked_ip?(addr.native, allow_local: allow_local)
        end
        return !allow_local if addr == LOOPBACK_IPV6

        ranges = allow_local ? ALWAYS_BLOCKED_RANGES : ALWAYS_BLOCKED_RANGES + BLOCKED_RANGES
        ranges.any? { |range| range.include?(addr) }
      rescue IPAddr::InvalidAddressError
        true
      end

      def resolve_ips(host, resolver: nil)
        begin
          return [ IPAddr.new(host) ]
        rescue IPAddr::InvalidAddressError
          # Not an IP literal; resolve via DNS.
        end

        raw_addresses = if resolver
          Array(resolver.call(host))
        else
          Resolv.getaddresses(host)
        end

        raw_addresses.filter_map do |addr|
          IPAddr.new(addr.to_s)
        rescue IPAddr::InvalidAddressError
          nil
        end
      rescue Resolv::ResolvError, SocketError
        []
      end
    end
  end
end
