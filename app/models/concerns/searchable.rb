# A record with a row in the full-text search index (Rapport::Search). The model
# defines search_title and search_body, and search_phone_numbers when it has
# phone numbers; this keeps the row in step after commit.
module Searchable
  extend ActiveSupport::Concern

  MERGED_PHONE_LINE = /^Phone: (.+)$/

  included do
    after_commit :refresh_search_entry, on: %i[ create update ]
    after_destroy_commit :remove_search_entry
  end

  def searchable?
    true
  end

  # Normalized match keys: the digits of every phone number the record holds.
  def search_keys
    Rapport::Search.phone_keys(search_phone_numbers)
  end

  # Phone numbers to index as digits; phone-type custom fields by default.
  def search_phone_numbers
    custom_phone_search_values
  end

  # "Phone: ..." lines a merge wrote into the notes (see RecordMerge), so a
  # merged-away number is still found by its digits.
  def merged_phone_numbers
    return [] unless respond_to?(:notes)

    notes.to_s.scan(MERGED_PHONE_LINE).flatten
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

    # Values of the record's phone-type custom fields, retired ones included
    # (as custom_and_tag_search_text includes them).
    def custom_phone_search_values
      return [] unless respond_to?(:custom_values_hash)

      custom_values_hash.filter_map do |key, value|
        field = CustomField.find_cached(self.class.name, key)
        value if field&.field_type == "phone"
      end
    end
end
