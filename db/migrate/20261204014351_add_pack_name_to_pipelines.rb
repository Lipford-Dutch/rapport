# Which pack installed a pipeline, so another pack cannot take it over. The
# default pipeline that already exists came from the general pack.
class AddPackNameToPipelines < ActiveRecord::Migration[8.1]
  def up
    add_column :pipelines, :pack_name, :string
    execute "UPDATE pipelines SET pack_name = 'general' WHERE key = 'default'"
  end

  def down
    remove_column :pipelines, :pack_name
  end
end
