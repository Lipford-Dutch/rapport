# The full-text search index: one SQLite FTS5 row per searchable record. It is a
# cache rebuilt from the records (Rapport::Search.rebuild!), never the truth.
class CreateSearchEntries < ActiveRecord::Migration[8.1]
  def change
    create_virtual_table :search_entries, :fts5, [
      "record_type UNINDEXED",
      "record_id UNINDEXED",
      "title",
      "body",
      "tokenize = 'unicode61 remove_diacritics 2'"
    ]
  end
end
