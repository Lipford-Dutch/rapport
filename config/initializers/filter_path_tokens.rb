# Some URLs carry their secret in the path: the inbound lead webhook
# (/hooks/in/:token) and each member's calendar feed (/calendar/:token.ics).
# The request log ("Started POST ...") and error reports print
# request.filtered_path, which filters query strings only; mask those
# segments too.
module Rapport
  module FilterPathTokens
    PATTERNS = [
      [ %r{\A/hooks/in/[^/?]+}, "/hooks/in/[FILTERED]" ],
      [ %r{\A/calendar/[^/?]+?\.ics}, "/calendar/[FILTERED].ics" ]
    ].freeze

    def self.mask(path)
      PATTERNS.reduce(path.to_s) { |masked, (pattern, replacement)| masked.sub(pattern, replacement) }
    end

    def filtered_path
      @filtered_path_tokens_masked ||= FilterPathTokens.mask(super)
    end
  end
end

ActiveSupport.on_load(:action_dispatch_request) { prepend Rapport::FilterPathTokens }
