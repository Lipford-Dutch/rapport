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

      CORE_COLUMNS = {
        "Contact" => %w[
          id first_name last_name email phone title notes company_id
          external_id archived_at created_at updated_at custom_values last_activity_at
        ].freeze,
        "Company" => %w[
          id name website phone address notes
          external_id archived_at created_at updated_at custom_values last_activity_at
        ].freeze,
        "Deal" => %w[
          id name contact_id company_id value owner_id pipeline_id stage_id
          status closed_at lost_reason expected_close_on
          external_id archived_at created_at updated_at custom_values last_activity_at
        ].freeze
      }.freeze

      def self.core_columns_for(record_type)
        base = CORE_COLUMNS.fetch(record_type, [])
        model = case record_type
        when "Contact" then Contact
        when "Company" then Company
        when "Deal" then Deal
        end
        return base unless model && table_available?(model)

        base | model.column_names
      end

      def self.table_available?(model)
        config = model.connection_db_config
        db_path = config.database
        return false if db_path != ":memory:" && !(File.file?(db_path) && File.size(db_path).positive?)

        model.table_exists?
      rescue ActiveRecord::ActiveRecordError
        false
      end

      SAMPLE_FILE_MAP = {
        "companies.csv" => "Company",
        "contacts.csv" => "Contact",
        "deals.csv" => "Deal",
        "tasks.csv" => "Task",
        "activities.csv" => "Activity"
      }.freeze

      PACK_KEYS = %w[name version description format source_note].freeze
      REQUIRED_PACK_KEYS = %w[name version description format].freeze

      PIPELINE_KEYS = %w[key name primary stages].freeze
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
