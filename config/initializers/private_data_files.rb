# Database files are created 0600 in the data folder (lib/rapport/data_dir.rb).
ActiveSupport.on_load(:active_record_sqlite3adapter) { prepend Rapport::DataDir::PrivateDatabaseFiles }
