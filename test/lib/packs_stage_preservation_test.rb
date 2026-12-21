require "test_helper"
require "tmpdir"

# Maintainer decision, 2026-12-09: a stage edited in the app wins over a pack
# reinstall, which only adds the stages that are missing.
class PacksStagePreservationTest < ActiveSupport::TestCase
  GENERAL_DIR = Rails.root.join("packs/general")

  setup do
    @dir = Dir.mktmpdir
    FileUtils.cp_r("#{GENERAL_DIR}/.", @dir)
    assert install.success?
    @pipeline = Pipeline.find_by!(key: "default")
  end

  teardown { FileUtils.rm_rf(@dir) }

  def install(**options) = Rapport::Packs::Installer.install(@dir, **options)

  def stages
    @pipeline.stages.reload.map { |s| s.slice("key", "name", "position", "probability", "rotting_days", "hidden").values }
  end

  # A newer version of the pack that changes every stage and adds two.
  def publish_new_version
    File.write(File.join(@dir, "pack.yml"), File.read(File.join(@dir, "pack.yml")).sub(/version: .*/, "version: 9.0.0"))
    list = [ %w[qualified New-Qualified], %w[lead New-Lead], %w[demo Demo], %w[proposal New-Proposal], %w[negotiation New-Negotiation], %w[signing Signing] ].map do |key, name|
      { "key" => key, "name" => name, "probability" => 99, "rotting_days" => 99, "hidden" => key == "lead" }
    end
    File.write(File.join(@dir, "pipelines.yml"), [ { "key" => "default", "name" => "Sales pipeline", "stages" => list } ].to_yaml)
  end

  def edit_in_app
    @pipeline.stages.find_by!(key: "lead").update!(name: "Enquiry", probability: 12, rotting_days: 3)
    @pipeline.stages.find_by!(key: "qualified").update!(probability: nil, rotting_days: nil)
    @pipeline.stages.find_by!(key: "proposal").update!(hidden: true)
    @pipeline.stages.create!(key: "site_visit", name: "Site visit", position: 9, probability: 60)
    @pipeline.move_stage!(@pipeline.stages.find_by!(key: "negotiation"), -1)
  end

  test "a forced reinstall and an update change no stage the owner edited, reordered, hid or added" do
    edit_in_app
    before = stages
    stamps = @pipeline.stages.pluck(:id, :updated_at)
    assert_equal %w[lead qualified negotiation proposal site_visit], before.map(&:first)

    assert install(force: true).success?
    assert_equal before, stages
    assert_equal stamps, @pipeline.stages.pluck(:id, :updated_at)

    publish_new_version
    assert install.success?
    kept = stages.reject { |s| %w[demo signing].include?(s.first) }
    assert_equal before.map { |s| s.values_at(0, 1, 3, 4, 5) }, kept.map { |s| s.values_at(0, 1, 3, 4, 5) }, "nothing but the position of a later stage moves"
  end

  test "missing stages go in after the stage the pack lists before them, with the pack's settings" do
    edit_in_app
    publish_new_version
    assert install.success?
    # demo follows lead in the pack, signing follows negotiation; both follow them here.
    assert_equal %w[lead demo qualified negotiation signing proposal site_visit], stages.map(&:first)
    assert_equal (0..6).to_a, stages.map { |s| s[2] }
    assert_equal [ "demo", "Demo", 1, 99, 99, false ], stages.second
  end

  test "a missing stage the pack lists first goes in first" do
    @pipeline.stages.find_by!(key: "lead").update_columns(key: "renamed_key")
    assert install(force: true).success?
    assert_equal %w[lead renamed_key qualified proposal negotiation], stages.map(&:first)
  end

  test "deals stay where they are, and the general pack no longer adds an expected close field" do
    deal = Deal.create!(name: "Kept", contact: contacts(:jordan), owner: users(:owner), stage: @pipeline.stages.first)
    edit_in_app
    publish_new_version
    assert_no_changes -> { deal.reload.stage_id } do
      assert install.success?
    end
    assert_not CustomField.exists?(record_type: "Deal", key: "expected_close_on")
    assert_includes SavedView.find_by!(key: "my_open_deals", record_type: "Deal").columns, "expected_close_on"
  end

  test "a pack exported when expected close was a custom field installs as the built-in one" do
    File.write(File.join(@dir, "pack.yml"), "---\nname: mine\nversion: 1.0.0\ndescription: Old export\nformat: 1\n")
    FileUtils.rm(File.join(@dir, "pipelines.yml"))
    FileUtils.rm_rf(File.join(@dir, "sample"))
    File.write(File.join(@dir, "fields.yml"), { "deal" => [ { "key" => "expected_close_on", "label" => "Expected close", "type" => "date" } ] }.to_yaml)
    File.write(File.join(@dir, "views.yml"), { "deal" => [ { "key" => "old_closing", "name" => "Closing", "columns" => %w[name custom.expected_close_on],
      "group_by" => "custom.expected_close_on", "sort" => { "field" => "custom.expected_close_on", "direction" => "asc" },
      "filters" => [ { "field" => "custom.expected_close_on", "op" => "gt", "value" => "@today" } ] } ] }.to_yaml)

    result = install
    assert result.success?, result.errors.inspect
    assert_not CustomField.exists?(record_type: "Deal", key: "expected_close_on")
    view = SavedView.find_by!(key: "old_closing")
    assert_equal [ %w[name expected_close_on], "expected_close_on", "expected_close_on", "expected_close_on" ],
      [ view.columns, view.group_by, view.sort["field"], view.filters.first["field"] ]
  end

  test "both shipped packs give every stage a probability that climbs and a rotting limit" do
    %w[general auto-dealer].each do |name|
      stages = Rapport::Packs::Catalog.find(name).pipelines.first["stages"]
      chances = stages.map { |s| s["probability"] }
      assert_equal chances.compact.sort.uniq, chances, name
      assert stages.all? { |s| s["rotting_days"].between?(1, 30) }, name
    end
    assert_equal Pipeline::DEFAULT_STAGES, Rapport::Packs::Catalog.find("general").pipelines.first["stages"].map { |s| s.values_at("key", "name", "probability", "rotting_days") }
  end

  test "reinstall and upgrade preserve in-app edits to custom fields and pipeline names, adding only missing options" do
    @pipeline.update!(name: "Our sales pipeline")
    source = CustomField.find_by!(record_type: "Contact", key: "source")
    source.update!(
      label: "Lead origin",
      required: true,
      group_name: "Intake",
      position: 5,
      options: %w[Referral Website Partner]
    )
    Current.clear_custom_fields_cache

    contact = contacts(:jordan)
    contact.update!(custom_values: contact.custom_values.merge("source" => "Partner"))
    assert contact.valid?

    # Forced reinstall of same version
    assert install(force: true).success?
    assert_equal "Our sales pipeline", @pipeline.reload.name
    source.reload
    assert_equal "Lead origin", source.label
    assert source.required?
    assert_equal "Intake", source.group_name
    assert_equal 5, source.position
    assert_equal %w[Referral Website Partner Inbound Outbound Other], source.options
    Current.clear_custom_fields_cache
    assert contact.reload.valid?

    # Upgrade to a newer version that changes pipeline name, field metadata, and adds an option + new field
    File.write(File.join(@dir, "pack.yml"), File.read(File.join(@dir, "pack.yml")).sub(/version: .*/, "version: 9.0.0"))
    File.write(File.join(@dir, "pipelines.yml"), [ {
      "key" => "default", "name" => "Renamed by pack",
      "stages" => [ { "key" => "lead", "name" => "Lead" } ]
    } ].to_yaml)
    File.write(File.join(@dir, "fields.yml"), {
      "contact" => [
        { "key" => "source", "label" => "Pack source", "type" => "select", "required" => false, "group" => "Pack", "options" => %w[Referral Social] },
        { "key" => "region", "label" => "Region", "type" => "text" }
      ]
    }.to_yaml)

    assert install.success?
    assert_equal "Our sales pipeline", @pipeline.reload.name
    source.reload
    assert_equal "Lead origin", source.label
    assert source.required?
    assert_equal "Intake", source.group_name
    assert_equal 5, source.position
    assert_equal %w[Referral Website Partner Inbound Outbound Other Social], source.options
    assert CustomField.exists?(record_type: "Contact", key: "region")
    Current.clear_custom_fields_cache
    assert contact.reload.valid?
  end
end
