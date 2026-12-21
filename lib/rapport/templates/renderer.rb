module Rapport
  module Templates
    # Fills a message template's {{merge variables}} with a record's values,
    # as plain text. Only the variables listed in VARIABLES, the business
    # (Business) and the record's active custom fields (CUSTOM) are known; each
    # is a fixed lookup, never a method name taken from the template, so
    # nothing in a template can run code. A known variable with no value
    # becomes an empty string; an unknown one is left as written. Both are
    # listed in #unfilled, with each [fill-in] the template asks the sender to
    # write. Substituted values are never scanned again, so a value that itself
    # contains "{{...}}" stays literal. The result is unescaped text: views
    # escape it like any other string.
    class Renderer
      TOKEN = /\{\{([^{}]*)\}\}/
      # Lowercase words in square brackets: written by the sender at send time.
      FILL_IN = /\[([a-z][a-z ]*[a-z])\]/
      # Both, read left to right so #unfilled lists them in the text's order.
      SCAN = Regexp.union(TOKEN, FILL_IN)

      VARIABLES = {
        "contact.first_name" => ->(c) { c.contact&.first_name },
        "contact.last_name" => ->(c) { c.contact&.last_name },
        "contact.full_name" => ->(c) { c.contact&.full_name },
        "contact.email" => ->(c) { c.contact&.email },
        "contact.phone" => ->(c) { c.contact&.phone },
        "contact.title" => ->(c) { c.contact&.title },
        "company.name" => ->(c) { c.company&.name },
        "company.website" => ->(c) { c.company&.website },
        "company.phone" => ->(c) { c.company&.phone },
        "deal.name" => ->(c) { c.deal&.name },
        "deal.value" => ->(c) { c.deal && Rapport::Money.format(c.deal.value) },
        "deal.stage" => ->(c) { c.deal&.stage&.name },
        "user.name" => ->(c) { c.user&.name },
        "user.first_name" => ->(c) { c.user&.name.to_s.split.first },
        "user.email" => ->(c) { c.user&.email_address },
        "business.name" => ->(_c) { Business.name },
        "business.phone" => ->(_c) { Business.phone }
      }.freeze

      # {{<record>.custom.<key>}}: the record in the context and its model,
      # whose active custom fields are the only keys looked up.
      CUSTOM = { "contact" => [ :contact, "Contact" ], "company" => [ :company, "Company" ], "deal" => [ :deal, "Deal" ] }.freeze
      CUSTOM_NAME = /\A(contact|company|deal)\.custom\.([a-z][a-z0-9_]*)\z/

      # Older single-word names used by the templates packs shipped before M16.
      ALIASES = {
        "contact_name" => "contact.first_name",
        "user_name" => "user.name"
      }.freeze

      UNKNOWN = Object.new.freeze

      Context = Struct.new(:contact, :company, :deal, :user, keyword_init: true)

      # unfilled: [{ variable:, reason: }] with reason "empty" (a known
      # variable with no value), "unknown" (left as written) or "fill_in".
      Result = Struct.new(:subject, :body, :contact, :unfilled, keyword_init: true) do
        def email = contact&.email.presence
        def phone = contact&.phone.presence
      end

      # The contact, company and deal a record stands for: a deal brings its
      # contact and company, a contact brings its company.
      def self.context_for(record, user: nil)
        case record
        when Deal
          Context.new(deal: record, contact: record.contact, company: record.company || record.contact&.company, user: user)
        when Contact
          Context.new(contact: record, company: record.company, user: user)
        when Company
          Context.new(company: record, user: user)
        else
          Context.new(user: user)
        end
      end

      def self.render(text, context)
        new(context).render(text)
      end

      def self.variable_names
        VARIABLES.keys
      end

      attr_reader :context

      def initialize(context)
        @context = context.is_a?(Context) ? context : Context.new(**context.to_h)
        @unfilled = {}
      end

      # What the texts rendered so far left unfilled, each once, in order.
      def unfilled
        @unfilled.map { |(variable, _), reason| { variable: variable, reason: reason } }
      end

      def render(text)
        text.to_s.gsub(SCAN) do |token|
          if $2
            note($2, "fill_in")
            next token
          end

          name = $1.strip
          value = lookup(ALIASES.fetch(name, name))
          if value.equal?(UNKNOWN)
            note(name, "unknown")
            token
          else
            value = value.to_s
            note(name, "empty") if value.strip.empty?
            value
          end
        end
      end

      private
        def lookup(name)
          if (variable = VARIABLES[name])
            variable.call(@context)
          elsif (match = CUSTOM_NAME.match(name))
            custom_value(*CUSTOM.fetch(match[1]), match[2])
          else
            UNKNOWN
          end
        end

        def custom_value(context_key, model_name, key)
          field = CustomField.active_for(model_name).find { |f| f.key == key }
          return UNKNOWN unless field

          record = @context[context_key]
          record && CustomValue.text(record, field)
        end

        # A fill-in and a variable may share words; each is listed once.
        def note(variable, reason)
          @unfilled[[ variable, reason == "fill_in" ]] ||= reason
        end
    end
  end
end
