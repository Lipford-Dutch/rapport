# The owner of a contact or company: who may be chosen, and how it reads.
module OwnersHelper
  # Active members, plus the record's own owner if they were deactivated since.
  def owner_choices(record)
    User.active.or(User.where(id: record.owner_id)).order(:name, :id)
  end

  # The owner select on a contact's or company's form: optional, "None" first.
  def owner_select(form, record, **html)
    form.collection_select :owner_id, owner_choices(record), :id, :name,
      { include_blank: "None" }, { class: "input", **html }
  end
end
