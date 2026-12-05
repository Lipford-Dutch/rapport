class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  SHORT_TEXT_MAX = 200
  LONG_TEXT_MAX = 100_000
end
