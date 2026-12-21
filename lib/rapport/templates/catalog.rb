module Rapport
  module Templates
    # Every merge variable a template can use today, grouped for the template
    # form: the built-in ones of Renderer::VARIABLES and each active custom
    # field of contacts, companies and deals. Every group applies to every
    # template kind; a record that is not there renders its group empty.
    module Catalog
      Variable = Struct.new(:name, :label) do
        def token = "{{#{name}}}"
      end
      Group = Struct.new(:label, :variables)

      LABELS = {
        "contact.first_name" => "First name", "contact.last_name" => "Last name", "contact.full_name" => "Full name",
        "contact.email" => "Email", "contact.phone" => "Phone", "contact.title" => "Title",
        "company.name" => "Name", "company.website" => "Website", "company.phone" => "Phone",
        "deal.name" => "Name", "deal.value" => "Value", "deal.stage" => "Stage",
        "user.name" => "Your name", "user.first_name" => "Your first name", "user.email" => "Your email",
        "business.name" => "Business name", "business.phone" => "Business phone"
      }.freeze

      GROUPS = [
        [ "Contact", "contact", "Contact" ], [ "Company", "company", "Company" ], [ "Deal", "deal", "Deal" ],
        [ "You", "user", nil ], [ "Business", "business", nil ]
      ].freeze

      module_function

      def groups
        GROUPS.map do |label, prefix, record_type|
          built_in = Renderer.variable_names.select { |name| name.start_with?("#{prefix}.") }
            .map { |name| Variable.new(name, LABELS.fetch(name, name)) }
          custom = record_type ? CustomField.active_for(record_type).map { |f| Variable.new("#{prefix}.custom.#{f.key}", f.label) } : []
          Group.new(label, built_in + custom)
        end
      end
    end
  end
end
