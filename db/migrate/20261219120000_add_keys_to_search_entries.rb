# Adds a keys column to the search index for normalized match keys, such as a
# phone number's digits (so "5551234567" finds "(555) 123-4567"). FTS5 tables
# cannot gain columns, so the table is recreated empty; the index is a cache and
# Rapport::Search.ensure_built! refills it on the next search (or run
# `bin/rapport search --rebuild`).
class AddKeysToSearchEntries < ActiveRecord::Migration[8.1]
  def up
    drop_table :search_entries
    create_virtual_table :search_entries, :fts5, [
      "record_type UNINDEXED",
      "record_id UNINDEXED",
      "title",
      "body",
      "keys",
      "tokenize = 'unicode61 remove_diacritics 2'"
    ]
  end

  def down
    drop_table :search_entries
    create_virtual_table :search_entries, :fts5, [
      "record_type UNINDEXED",
      "record_id UNINDEXED",
      "title",
      "body",
      "tokenize = 'unicode61 remove_diacritics 2'"
    ]
  end
end
