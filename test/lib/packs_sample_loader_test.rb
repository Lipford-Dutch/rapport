require "test_helper"

class PacksSampleLoaderTest < ActiveSupport::TestCase
  GENERAL_DIR = Rails.root.join("packs/general")

  def with_pack_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{GENERAL_DIR}/.", dir)
      yield Pathname(dir)
    end
  end

  test "sample deals link to contacts and companies by external id through the importer" do
    result = Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, force: true, owner: users(:owner))
    assert result.success?, result.errors.join("\n")

    deal = Deal.find_by!(external_id: "gen-d-1")
    assert_equal [ "gen-c-1", "gen-co-1", "proposal", users(:owner) ],
      [ deal.contact.external_id, deal.company.external_id, deal.stage.key, deal.owner ]
    assert_equal Date.new(2026, 6, 30), deal.expected_close_on
    assert_empty deal.custom_values
    assert_equal %w[design], Company.find_by!(external_id: "gen-co-1").tag_names
  end

  test "loading again keeps a sample deal where a member moved it" do
    Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, force: true, owner: users(:owner))
    deal = Deal.find_by!(external_id: "gen-d-1")
    deal.move_to!(deal.pipeline.stages.first, by: users(:owner))
    deal.win!(by: users(:owner))

    again = Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, force: true, owner: users(:owner))
    assert again.success?, again.errors.join("\n")
    assert_equal [ "won", deal.pipeline.stages.first ], deal.reload.then { |d| [ d.status, d.stage ] }
  end

  test "a bad sample row fails the install and rolls everything back" do
    with_pack_copy do |dir|
      File.write(dir.join("sample/deals.csv"), "external_id,name,contact_external_id\nbad-1,Nobody's deal,no-such-contact\n")
      counts = [ Company.count, Contact.count, Deal.count, CustomField.count ]

      result = Rapport::Packs::Installer.install(dir, sample: true, force: true, owner: users(:owner))
      assert_not result.success?
      assert_match "sample/deals.csv: line 2: no contact has external_id no-such-contact", result.errors.join
      assert_equal counts, [ Company.count, Contact.count, Deal.count, CustomField.count ]
    end
  end

  test "a sample column that is no field fails the install" do
    with_pack_copy do |dir|
      File.write(dir.join("sample/companies.csv"), "external_id,name,shoe_size\nx-1,Shoe Co,9\n")
      result = Rapport::Packs::Installer.install(dir, sample: true, force: true, owner: users(:owner))
      assert_match "sample/companies.csv: no company field for column shoe_size", result.errors.join
    end
  end

  test "pack loading reads samples as UTF-8 CSV" do
    with_pack_copy do |dir|
      File.binwrite(dir.join("sample/companies.csv"), "external_id,name\nx-1,Caf\xE9\n".b)
      pack = Rapport::Packs::Loader.load(dir)
      assert pack.load_errors.any? { |e| e.include?("sample/companies.csv: invalid CSV") && e.include?("not UTF-8") }, pack.load_errors.inspect
    end
  end
end
