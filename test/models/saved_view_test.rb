require "test_helper"

class SavedViewTest < ActiveSupport::TestCase
  test "a copy starts private and ownership of team views stays with the creator" do
    view = saved_views(:with_email).duplicate
    assert_not view.shared?
    view.update!(created_by: users(:member))
    assert_not SavedView.visible_to(nil).exists?(view.id)
    assert_not view.manageable_by?(users(:owner))
    assert view.manageable_by?(users(:member))
    view.update!(shared: true)
    assert view.manageable_by?(users(:owner))
    assert view.manageable_by?(users(:member))
    assert_not view.duplicate.shared?
  end

  test "pack installation and export leave a private view with a matching key alone" do
    view = SavedView.create!(record_type: "Contact", name: "Personal sources", key: "referrals", created_by: users(:member))
    Rapport::Packs::Installer.install(Rails.root.join("packs/general"))
    assert_not view.reload.shared?
    assert_equal "Personal sources", view.name
    assert_nil view.pack_name
    Dir.mktmpdir do |dir|
      Rapport::Packs::Exporter.export(dir, force: true)
      assert_no_match view.name, File.read(File.join(dir, "views.yml"))
    end
  end
end
