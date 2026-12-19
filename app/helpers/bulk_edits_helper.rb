# The checkboxes that pick rows for the bulk bar (shared/_bulk_select). They
# sit in the table, outside the bar's form, and join it through form=.
module BulkEditsHelper
  def bulk_form_id(record_type)
    "bulk-form-#{record_type}"
  end

  def bulk_checkbox(record_type, record, label:)
    check_box_tag "ids[]", record.id, false,
      id: "bulk_pick_#{record_type}_#{record.id}",
      form: bulk_form_id(record_type),
      class: "bulk-check",
      aria: { label: "Select #{label}" },
      data: { bulk_select_target: "row", action: "bulk-select#update" }
  end

  def bulk_select_all(record_type)
    check_box_tag "bulk_all", "1", false,
      id: "bulk_all_#{record_type}",
      class: "bulk-check",
      aria: { label: "Select every #{record_type.singularize} on this page" },
      data: { bulk_select_target: "all", action: "bulk-select#toggleAll" }
  end
end
