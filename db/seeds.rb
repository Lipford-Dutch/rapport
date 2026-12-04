# Idempotent: safe to run on every `bin/rails db:prepare` or `db:seed`.
# Installs the general pack (reusing the default pipeline by key).
result = Rapport::Packs::Installer.install(Rails.root.join("packs/general"))
raise "Failed to install general pack: #{result.errors.join('; ')}" unless result.success?
