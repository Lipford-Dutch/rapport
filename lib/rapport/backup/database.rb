module Rapport
  module Backup
    # The Rails side of a restore: let go of the old files before the swap,
    # then migrate, recreate the rebuildable databases and refill search.
    module Database
      module_function

      def disconnect
        ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
      end

      def prepare
        saved = [ ActiveRecord.dump_schema_after_migration, ENV["SKIP_TEST_DATABASE"] ]
        ActiveRecord.dump_schema_after_migration = false
        ENV["SKIP_TEST_DATABASE"] = "1"
        ActiveRecord::Tasks::DatabaseTasks.prepare_all
        Rapport::Search.rebuild!
      ensure
        ActiveRecord.dump_schema_after_migration = saved[0]
        ENV["SKIP_TEST_DATABASE"] = saved[1]
      end

      # The newest migration this app ships.
      def app_schema_version
        ActiveRecord::Base.connection_pool.migration_context.migrations.map(&:version).max.to_i
      end
    end
  end
end
