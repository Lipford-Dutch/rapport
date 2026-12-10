# Tells a member adding a contact or company that one like it is already here:
# on the form as they type, and on the new record's page in case they saved
# without seeing it. It never stops the record being made.
module DuplicateWarning
  extend ActiveSupport::Concern

  private
    def render_duplicates(record)
      render partial: "shared/duplicates", locals: { record: record, duplicates: record.possible_duplicates }
    end

    # Read by shared/_duplicate_notice on the page the save goes to.
    def warn_of_duplicates(record)
      flash[:duplicates_of] = record.to_global_id.to_s
    end
end
