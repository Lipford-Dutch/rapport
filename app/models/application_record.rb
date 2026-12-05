class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  SHORT_TEXT_MAX = 200
  LONG_TEXT_MAX = 100_000

  # A length limit that applies when the field is written. A record that
  # already holds a longer value (from before the limits) can still be
  # archived, moved or edited elsewhere; changing that field must fit.
  def self.validates_length_when_changed(*attributes, maximum:)
    attributes.each do |attribute|
      validates attribute, length: { maximum: maximum }, allow_nil: true,
        if: -> { new_record? || will_save_change_to_attribute?(attribute.to_s) }
    end
  end
end
