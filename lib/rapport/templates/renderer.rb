module Rapport
  module Templates
    # Fills a message template's {{merge variables}} with a record's values,
    # as plain text. Only the variables listed in VARIABLES are known; each is
    # a fixed lookup, never a method name taken from the template, so nothing
    # in a template can run code. A known variable with no value becomes an
    # empty string; an unknown one is left as written, for the sender to fill.
    # Substituted values are never scanned again, so a value that itself
    # contains "{{...}}" stays literal. The result is unescaped text: views
    # escape it like any other string.
    class Renderer
      TOKEN = /\{\{\s*([a-z_]+(?:\.[a-z_]+)?)\s*\}\}/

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
        "deal.value" => ->(c) { c.deal && ActiveSupport::NumberHelper.number_to_currency(c.deal.value || 0) },
        "deal.stage" => ->(c) { c.deal&.stage&.name },
        "user.name" => ->(c) { c.user&.name },
        "user.email" => ->(c) { c.user&.email_address }
      }.freeze

      # Older single-word names used by the templates packs shipped before M16.
      ALIASES = {
        "contact_name" => "contact.first_name",
        "user_name" => "user.name"
      }.freeze

      Context = Struct.new(:contact, :company, :deal, :user, keyword_init: true)

      Result = Struct.new(:subject, :body, :contact, keyword_init: true) do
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

      def initialize(context)
        @context = context.is_a?(Context) ? context : Context.new(**context.to_h)
      end

      def render(text)
        text.to_s.gsub(TOKEN) do |token|
          name = ALIASES.fetch($1, $1)
          lookup = VARIABLES[name]
          lookup ? lookup.call(@context).to_s : token
        end
      end
    end
  end
end
