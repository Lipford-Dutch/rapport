# Message templates become editable in the app (M16): a template is archived,
# never deleted, and an email template can carry its own subject line.
class AddArchivedAtAndSubjectToMessageTemplates < ActiveRecord::Migration[8.1]
  def change
    add_column :message_templates, :subject, :string
    add_column :message_templates, :archived_at, :datetime
    add_index :message_templates, :archived_at
  end
end
