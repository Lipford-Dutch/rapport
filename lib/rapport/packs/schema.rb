module Rapport
  module Packs
    # Central registry of every key and constraint the pack validator enforces.
    # Referenced by both Validator and the docs/PACKS.md coverage test.
    module Schema
      FORMAT_VERSION = 1
      MAX_FILE_BYTES = 1_048_576
      MAX_FILES = 100

      RECORD_TYPE_MAP = {
        "contact" => "Contact",
        "company" => "Company",
        "deal" => "Deal"
      }.freeze

      SAMPLE_FILE_MAP = {
        "companies.csv" => "Company",
        "contacts.csv" => "Contact",
        "deals.csv" => "Deal"
      }.freeze

      PACK_KEYS = %w[name version description format source_note].freeze
      REQUIRED_PACK_KEYS = %w[name version description format].freeze

      PIPELINE_KEYS = %w[key name stages].freeze
      STAGE_KEYS = %w[key name hidden probability rotting_days].freeze

      FIELD_KEYS = %w[key label type options required group].freeze
      REQUIRED_FIELD_KEYS = %w[key label type].freeze

      VIEW_KEYS = %w[key name filters sort columns group_by].freeze
      REQUIRED_VIEW_KEYS = %w[key name].freeze
      FILTER_KEYS = %w[field op value].freeze
      SORT_KEYS = %w[field direction].freeze

      TEMPLATE_KEYS = %w[name kind subject].freeze

      SCHEDULE_KEYS = %w[key name start steps].freeze
      REQUIRED_SCHEDULE_KEYS = %w[key name start steps].freeze
      SCHEDULE_STEP_KEYS = TaskSchedule::STEP_KEYS
      SCHEDULE_STARTS = TaskSchedule::START_TRIGGERS

      NAME_FORMAT = /\A[a-z][a-z0-9-]*\z/
      VERSION_FORMAT = /\A\d+\.\d+\.\d+\z/
      PIPELINE_KEY_FORMAT = /\A[a-z0-9_-]+\z/
      FIELD_KEY_FORMAT = CustomField::KEY_FORMAT
      VIEW_KEY_FORMAT = SavedView::KEY_FORMAT
      TEMPLATE_KEY_FORMAT = MessageTemplate::KEY_FORMAT
      SCHEDULE_KEY_FORMAT = TaskSchedule::KEY_FORMAT

      def self.all_documented_keys
        (PACK_KEYS + PIPELINE_KEYS + STAGE_KEYS + FIELD_KEYS +
          VIEW_KEYS + FILTER_KEYS + SORT_KEYS + TEMPLATE_KEYS +
          SCHEDULE_KEYS + SCHEDULE_STEP_KEYS + SCHEDULE_STARTS +
          RECORD_TYPE_MAP.keys + CustomField::FIELD_TYPES +
          SavedView::OPS + SavedView::DIRECTIONS + MessageTemplate::KINDS).uniq.sort
      end
    end
  end
end
