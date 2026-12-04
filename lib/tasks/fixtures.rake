# Exclude pack fixture folders (test/fixtures/packs/) from db:fixtures:load.
if Rake::Task.task_defined?("db:fixtures:load")
  Rake::Task["db:fixtures:load"].prerequisites.unshift("db:fixtures:exclude_packs")
end

namespace :db do
  namespace :fixtures do
    task :exclude_packs do
      next if ENV["FIXTURES"].present?

      fixtures_dir = Rails.root.join("test/fixtures").to_s
      files = Dir["#{fixtures_dir}/**/*.yml"]
      files.reject! { |f| f.start_with?("#{fixtures_dir}/files/", "#{fixtures_dir}/packs/") }
      ENV["FIXTURES"] = files.map { |f| f.delete_prefix("#{fixtures_dir}/").delete_suffix(".yml") }.sort.join(",")
    end
  end
end
