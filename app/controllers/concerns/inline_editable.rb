module InlineEditable
  extend ActiveSupport::Concern

  private
    def render_inline_edit_if_requested(record, allowed_fields:, companies: nil)
      field_key = params[:field].to_s
      return false if field_key.blank?

      spec = resolve_inline_field(record, field_key, allowed_fields: allowed_fields, companies: companies)
      return false unless spec

      render_inline_field_form(record, spec, status: :ok)
      true
    end

    def render_inline_error_if_requested(record, allowed_fields:, companies: nil)
      field_key = params[:inline_field].to_s
      return false if field_key.blank?

      spec = resolve_inline_field(record, field_key, allowed_fields: allowed_fields, companies: companies)
      return false unless spec

      render_inline_field_form(record, spec, status: :unprocessable_entity)
      true
    end

    def render_inline_field_form(record, spec, status:)
      render template: "shared/inline_field_edit",
        locals: { record: record, spec: spec },
        layout: (turbo_frame_request? ? false : "application"),
        status: status
    end

    def resolve_inline_field(record, field_key, allowed_fields:, companies: nil)
      if field_key.start_with?("custom:")
        key = field_key.delete_prefix("custom:")
        custom_field = record.class.active_custom_field(key)
        return nil unless custom_field

        { kind: :custom, field_key: field_key, label: custom_field.label, custom_field: custom_field }
      elsif allowed_fields.key?(field_key)
        allowed_fields[field_key].merge(field_key: field_key, companies: companies)
      end
    end
end
