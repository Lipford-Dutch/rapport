# A record with a row in the full-text search index (Rapport::Search). The model
# defines search_title and search_body; this keeps the row in step after commit.
module Searchable
  extend ActiveSupport::Concern

  included do
    after_commit :refresh_search_entry, on: %i[ create update ]
    after_destroy_commit :remove_search_entry
  end

  def searchable?
    true
  end

  def refresh_search_entry
    Rapport::Search.index(self)
  end

  def remove_search_entry
    Rapport::Search.remove(self)
  end

  private
    # Custom field values and tags as search text, for search_body.
    def custom_and_tag_search_text
      values = custom_values_hash.values.map(&:to_s)
      [ *values, *tag_names ].join(" ")
    end
end
