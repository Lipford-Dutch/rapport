require "test_helper"
require "tmpdir"
require "fileutils"

class PacksInstallerExporterTest < ActiveSupport::TestCase
  GENERAL_DIR = Rails.root.join("packs/general")

  def clear_pack_tables!
    DealStageChange.delete_all
    Deal.delete_all
    Stage.delete_all
    Pipeline.delete_all
    CustomField.delete_all
    SavedView.delete_all
    MessageTemplate.delete_all
    InstalledPack.delete_all
    Current.clear_custom_fields_cache
  end

  test "empty install and byte-for-byte export round trip" do
    clear_pack_tables!

    result = Rapport::Packs::Installer.install(GENERAL_DIR)
    assert result.success?, result.errors.join("\n")
    assert_equal "general", InstalledPack.find_by!(name: "general").name
    assert_equal 1, Pipeline.count
    assert_equal 4, Stage.count
    assert_equal 2, CustomField.count
    assert_equal [ [ 10, 7 ], [ 25, 10 ], [ 50, 14 ], [ 75, 14 ] ], Pipeline.find_by!(key: "default").stages.pluck(:probability, :rotting_days)
    assert_equal 6, SavedView.count
    assert_equal 3, MessageTemplate.count

    Dir.mktmpdir do |out_dir|
      export_result = Rapport::Packs::Exporter.export(out_dir)
      assert export_result.success?, export_result.error

      %w[pack.yml pipelines.yml fields.yml views.yml].each do |filename|
        expected = File.read(GENERAL_DIR.join(filename))
        actual = File.read(File.join(out_dir, filename))
        assert_equal expected, actual, "#{filename} did not round-trip byte for byte"
      end

      # Refuses non-empty target without --force
      refused = Rapport::Packs::Exporter.export(out_dir, force: false)
      assert_not refused.success?
      assert_match "not empty", refused.error

      forced = Rapport::Packs::Exporter.export(out_dir, force: true)
      assert forced.success?
    end
  end

  test "install into existing data preserves user records and reuses default pipeline by key" do
    InstalledPack.delete_all
    existing_pipeline_id = pipelines(:default).id
    existing_contact_count = Contact.count
    existing_deal_count = Deal.count
    existing_field_count = CustomField.count

    result = Rapport::Packs::Installer.install(GENERAL_DIR)
    assert result.success?, result.errors.join("\n")

    assert_equal existing_pipeline_id, Pipeline.find_by!(key: "default").id
    assert_equal existing_contact_count, Contact.count
    assert_equal existing_deal_count, Deal.count
    assert_operator CustomField.count, :>, existing_field_count
  end

  test "installing same version twice changes nothing and does not move updated_at" do
    clear_pack_tables!

    first = Rapport::Packs::Installer.install(GENERAL_DIR)
    assert first.success?

    timestamps = {
      pack: InstalledPack.pluck(:id, :updated_at),
      pipelines: Pipeline.pluck(:id, :updated_at),
      stages: Stage.pluck(:id, :updated_at),
      fields: CustomField.pluck(:id, :updated_at),
      views: SavedView.pluck(:id, :updated_at),
      templates: MessageTemplate.pluck(:id, :updated_at)
    }

    travel 5.minutes do
      second = Rapport::Packs::Installer.install(GENERAL_DIR)
      assert second.success?
      assert second.unchanged?
    end

    assert_equal timestamps[:pack], InstalledPack.pluck(:id, :updated_at)
    assert_equal timestamps[:pipelines], Pipeline.pluck(:id, :updated_at)
    assert_equal timestamps[:stages], Stage.pluck(:id, :updated_at)
    assert_equal timestamps[:fields], CustomField.pluck(:id, :updated_at)
    assert_equal timestamps[:views], SavedView.pluck(:id, :updated_at)
    assert_equal timestamps[:templates], MessageTemplate.pluck(:id, :updated_at)
  end

  test "upgrade to newer version adds new items and refuses downgrade without force" do
    clear_pack_tables!

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: demo\nversion: 1.0.0\ndescription: Demo v1\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ncontact:\n- key: tier\n  label: Tier\n  type: text\n")

      assert Rapport::Packs::Installer.install(dir).success?
      assert_equal "1.0.0", InstalledPack.find_by!(name: "demo").version

      # Upgrade to 1.1.0 leaves existing field label alone and adds a new field
      File.write(File.join(dir, "pack.yml"), "---\nname: demo\nversion: 1.1.0\ndescription: Demo v1.1\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ncontact:\n- key: tier\n  label: Account tier\n  type: text\n- key: score\n  label: Score\n  type: number\n")

      up = Rapport::Packs::Installer.install(dir)
      assert up.success?, up.errors.join("\n")
      assert_equal "1.1.0", InstalledPack.find_by!(name: "demo").version
      assert_equal "Tier", CustomField.find_by!(record_type: "Contact", key: "tier").label
      assert CustomField.exists?(record_type: "Contact", key: "score")

      # Downgrade refused without force
      File.write(File.join(dir, "pack.yml"), "---\nname: demo\nversion: 1.0.0\ndescription: Demo v1\nformat: 1\n")
      down = Rapport::Packs::Installer.install(dir)
      assert_not down.success?
      assert down.errors.any? { |e| e.include?("cannot downgrade") }
      assert_equal "1.1.0", InstalledPack.find_by!(name: "demo").version

      # Downgrade allowed with force, and does not delete the v1.1 field
      forced = Rapport::Packs::Installer.install(dir, force: true)
      assert forced.success?, forced.errors.join("\n")
      assert_equal "1.0.0", InstalledPack.find_by!(name: "demo").version
      assert CustomField.exists?(record_type: "Contact", key: "score")
    end
  end

  test "changing an existing field type is refused" do
    clear_pack_tables!

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: typed\nversion: 1.0.0\ndescription: Typed\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ncontact:\n- key: rating\n  label: Rating\n  type: text\n")
      assert Rapport::Packs::Installer.install(dir).success?

      File.write(File.join(dir, "pack.yml"), "---\nname: typed\nversion: 2.0.0\ndescription: Typed\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ncontact:\n- key: rating\n  label: Rating\n  type: number\n")

      result = Rapport::Packs::Installer.install(dir)
      assert_not result.success?
      assert result.errors.any? { |e| e.include?("fields.yml: contact[0].type:") && e.include?("rating") }
      assert_equal "text", CustomField.find_by!(record_type: "Contact", key: "rating").field_type
    end
  end

  test "failure mid-install rolls everything back" do
    clear_pack_tables!

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: rollback-test\nversion: 1.0.0\ndescription: Rollback\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), "---\n- key: sales\n  name: Sales\n  stages:\n  - key: s1\n    name: Stage 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ncontact:\n- key: note_code\n  label: Note code\n  type: text\n")

      failing_installer = Class.new(Rapport::Packs::Installer) do
        private
          def record_installation(_pack, _existing)
            raise ActiveRecord::RecordInvalid.new(InstalledPack.new)
          end
      end

      result = failing_installer.new(dir).install
      assert_not result.success?

      assert_equal 0, Pipeline.count
      assert_equal 0, CustomField.count
      assert_equal 0, InstalledPack.count
    end
  end

  test "a pack cannot install into a pipeline another pack owns, and its own pipelines go after the others" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    assert_equal "general", Pipeline.find_by!(key: "default").pack_name

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.0\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), "---\n- key: default\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n")
      result = Rapport::Packs::Installer.install(dir)
      assert_not result.success?
      assert_equal [ 'pipelines.yml: [0].key: pipeline "default" belongs to the general pack; the studio pack must use its own pipeline key' ], result.errors
      assert_equal %w[lead qualified proposal negotiation], Pipeline.find_by!(key: "default").stages.map(&:key)

      File.write(File.join(dir, "pipelines.yml"), "---\n- key: projects\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n")
      assert Rapport::Packs::Installer.install(dir).success?
    end
    assert_equal [ [ "default", "general" ], [ "projects", "studio" ] ], Pipeline.ordered.pluck(:key, :pack_name)
    assert_equal "default", Pipeline.current.key
  end

  test "a stage's hidden flag validates, installs, exports, and stays as the app has it on a reinstall" do
    clear_pack_tables!
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.0\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), "---\n- key: projects\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n  - key: retired\n    name: Retired\n    hidden: yes-please\n")
      result = Rapport::Packs::Installer.install(dir)
      assert_not result.success?
      assert_equal [ "pipelines.yml: [0].stages[1].hidden: must be true or false" ], result.errors

      File.write(File.join(dir, "pipelines.yml"), "---\n- key: projects\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n  - key: retired\n    name: Retired\n    hidden: true\n")
      assert Rapport::Packs::Installer.install(dir).success?
      pipeline = Pipeline.find_by!(key: "projects")
      assert_equal [ [ "inquiry", false ], [ "retired", true ] ], pipeline.stages.map { |s| [ s.key, s.hidden? ] }

      Dir.mktmpdir do |out|
        Rapport::Packs::Exporter.export(out)
        exported = YAML.safe_load_file(File.join(out, "pipelines.yml"))
        assert_equal [ { "key" => "inquiry", "name" => "Inquiry" }, { "key" => "retired", "name" => "Retired", "hidden" => true } ],
          exported.first["stages"]
        assert_empty Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(out))
      end

      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.1\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), "---\n- key: projects\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n  - key: retired\n    name: Retired\n")
      assert Rapport::Packs::Installer.install(dir).success?
      assert pipeline.stages.find_by!(key: "retired").hidden?, "a pack never changes a stage already there"
    end
  end

  test "a stage's rotting_days validates, installs, exports and survives a reinstall that leaves it out" do
    clear_pack_tables!
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.0\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), "---\n- key: projects\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n    rotting_days: 0\n  - key: quote\n    name: Quote\n    rotting_days: soon\n")
      result = Rapport::Packs::Installer.install(dir)
      assert_not result.success?
      assert_equal [ "pipelines.yml: [0].stages[0].rotting_days: must be a whole number of days from 1 to 3650",
                     "pipelines.yml: [0].stages[1].rotting_days: must be a whole number of days from 1 to 3650" ], result.errors

      File.write(File.join(dir, "pipelines.yml"), "---\n- key: projects\n  name: Projects\n  stages:\n  - key: inquiry\n    name: Inquiry\n    rotting_days: 7\n  - key: quote\n    name: Quote\n")
      assert Rapport::Packs::Installer.install(dir).success?
      pipeline = Pipeline.find_by!(key: "projects")
      assert_equal [ [ "inquiry", 7 ], [ "quote", nil ] ], pipeline.stages.map { |s| [ s.key, s.rotting_days ] }

      Dir.mktmpdir do |out|
        Rapport::Packs::Exporter.export(out)
        exported = YAML.safe_load_file(File.join(out, "pipelines.yml"))
        assert_equal [ { "key" => "inquiry", "name" => "Inquiry", "rotting_days" => 7 }, { "key" => "quote", "name" => "Quote" } ],
          exported.first["stages"]
        assert_empty Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(out))
      end

      # An owner sets Quote's limit; a reinstall that leaves rotting_days out keeps it.
      pipeline.stages.find_by!(key: "quote").update!(rotting_days: 21)
      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.1\ndescription: Studio\nformat: 1\n")
      assert Rapport::Packs::Installer.install(dir).success?
      assert_equal [ 7, 21 ], pipeline.stages.reload.map(&:rotting_days)
    end
  end

  test "first-run setup makes the chosen pack's pipeline primary and archives the unused general one" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    dealer = Rapport::Packs::Catalog.find("auto-dealer")

    result = Rapport::Packs::FirstRun.install(dealer, owner: users(:owner))
    assert result.success?, result.errors.join("\n")
    assert_equal "road_to_the_sale", Pipeline.current.key
    assert Pipeline.find_by!(key: "default").archived?
    assert_equal [ "road_to_the_sale" ], Pipeline.active.pluck(:key)
  end

  test "first-run setup keeps a general pipeline that has deals, and choosing general archives nothing" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, owner: users(:owner)).success?
    assert Rapport::Packs::FirstRun.install(Rapport::Packs::Catalog.find("auto-dealer"), owner: users(:owner)).success?
    assert Pipeline.find_by!(key: "default").active?
    assert_equal "road_to_the_sale", Pipeline.current.key

    clear_pack_tables!
    assert Rapport::Packs::FirstRun.install(Rapport::Packs::Catalog.find("general"), owner: users(:owner)).success?
    assert_equal [ "default" ], Pipeline.active.pluck(:key)
  end

  test "sample deals without any member are refused, and nothing is installed" do
    Task.delete_all
    Activity.delete_all
    DealStageChange.delete_all
    Deal.delete_all
    Session.delete_all
    User.delete_all
    InstalledPack.where(name: "general").delete_all

    result = Rapport::Packs::Installer.install(Rails.root.join("packs/general"), sample: true)

    assert_not result.success?
    assert_match(/sample deals need a member/, result.errors.join)
    assert_not InstalledPack.exists?(name: "general")
  end

  test "sample data loads idempotently by external_id" do
    result = Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, owner: users(:owner))
    assert result.success?, result.errors.join("\n")

    assert Company.exists?(external_id: "gen-co-1")
    assert Contact.exists?(external_id: "gen-c-1")
    assert Deal.exists?(external_id: "gen-d-1")

    counts = [ Company.count, Contact.count, Deal.count ]
    again = Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, owner: users(:owner))
    assert again.success?
    assert_equal counts, [ Company.count, Contact.count, Deal.count ]
  end

  AUTO_DEALER_DIR = Rails.root.join("packs/auto-dealer")

  test "a setup with two packs' pipelines exports under its own name and installs over a fresh general install" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    assert Rapport::Packs::Installer.install(AUTO_DEALER_DIR, primary: true).success?

    Dir.mktmpdir do |out|
      assert Rapport::Packs::Exporter.export(out).success?
      meta = YAML.safe_load_file(File.join(out, "pack.yml"))
      assert_equal "custom-pack", meta["name"]
      assert_equal "1.0.0", meta["version"]
      assert_not meta.key?("source_note")
      assert_equal %w[road_to_the_sale default], YAML.safe_load_file(File.join(out, "pipelines.yml")).map { |p| p["key"] }
      assert_equal [ true, nil ], YAML.safe_load_file(File.join(out, "pipelines.yml")).map { |p| p["primary"] }

      clear_pack_tables!
      assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
      result = Rapport::Packs::Installer.install(out)
      assert result.success?, result.errors.inspect
      assert_equal [ [ "road_to_the_sale", "custom-pack" ], [ "default", "general" ] ], Pipeline.ordered.pluck(:key, :pack_name)
      assert_equal "road_to_the_sale", Pipeline.current.key

      # Making another pipeline main in the app wins over force reinstall and version upgrade.
      Pipeline.find_by!(key: "default").make_primary!
      assert_equal "default", Pipeline.current.key

      assert Rapport::Packs::Installer.install(out, force: true).success?
      assert_equal "default", Pipeline.current.key

      File.write(File.join(out, "pack.yml"), File.read(File.join(out, "pack.yml")).sub("version: 1.0.0", "version: 1.1.0"))
      assert Rapport::Packs::Installer.install(out).success?
      assert_equal "default", Pipeline.current.key
    end

    Dir.mktmpdir do |out|
      assert Rapport::Packs::Exporter.export(out, name: "our-store").success?
      assert_equal "our-store", YAML.safe_load_file(File.join(out, "pack.yml"))["name"]
    end
  end

  test "another pack's pipeline is accepted only exactly as it stands" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    same = "---\n- key: default\n  name: Sales pipeline\n  stages:\n" +
      Pipeline.find_by!(key: "default").stages.map { |s| "  - key: #{s.key}\n    name: #{s.name}\n" }.join
    assert_equal "Sales pipeline", Pipeline.find_by!(key: "default").name

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.0\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), same)
      assert Rapport::Packs::Installer.install(dir).success?
      assert_equal "general", Pipeline.find_by!(key: "default").pack_name

      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.1\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), same + "  - key: extra\n    name: Extra\n")
      result = Rapport::Packs::Installer.install(dir)
      assert_not result.success?
      assert_match "belongs to the general pack", result.errors.first
    end
  end

  test "export leaves out what depends on a retired field, says so, and the result validates" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(AUTO_DEALER_DIR).success?
    CustomField.find_by!(record_type: "Deal", key: "next_follow_up_on").retire!
    Current.clear_custom_fields_cache

    Dir.mktmpdir do |out|
      result = Rapport::Packs::Exporter.export(out)
      assert result.success?
      views = YAML.safe_load_file(File.join(out, "views.yml")).fetch("deal")
      assert_no_match(/next_follow_up_on/, File.read(File.join(out, "views.yml")))
      assert_operator views.size, :<, SavedView.for_record_type("Deal").count
      assert result.notes.any? { |n| n.match?(/\Aleft out the deal view "[a-z_]+": it filters on custom\.next_follow_up_on, which is retired\z/) }, result.notes.inspect
      assert result.notes.any? { |n| n.match?(/is exported without custom\.next_follow_up_on, which is retired\z/) }, result.notes.inspect

      pack = Rapport::Packs::Loader.load(out)
      assert_empty Rapport::Packs::Validator.validate(pack)
    end
  end

  test "an export with nothing retired has no notes" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    Dir.mktmpdir { |out| assert_empty Rapport::Packs::Exporter.export(out).notes }
  end

  test "export treats custom:<key> like custom.<key> when the field is retired" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(AUTO_DEALER_DIR).success?
    view = SavedView.for_record_type("Deal").ordered.first
    view.update_columns(sort: { "field" => "custom:next_follow_up_on", "direction" => "asc" },
      columns: view.column_list + [ "custom:next_follow_up_on" ])
    CustomField.find_by!(record_type: "Deal", key: "next_follow_up_on").retire!
    Current.clear_custom_fields_cache

    Dir.mktmpdir do |out|
      assert Rapport::Packs::Exporter.export(out).success?
      assert_no_match(/next_follow_up_on/, File.read(File.join(out, "views.yml")))
      assert_empty Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(out))
    end
  end

  test "--primary never promotes or restores a pipeline another pack owns" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    assert Rapport::Packs::Installer.install(AUTO_DEALER_DIR, primary: true).success?
    general = Pipeline.find_by!(key: "default")
    general.archive!
    copy = "---\n- key: default\n  name: #{general.name}\n  stages:\n" +
      general.stages.map { |s| "  - key: #{s.key}\n    name: #{s.name}\n" }.join

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: studio\nversion: 1.0.0\ndescription: Studio\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), copy)
      result = Rapport::Packs::Installer.install(dir, primary: true)
      assert result.success?
      assert result.notes.any? { |n| n.include?("did not make pipeline \"default\" primary") && n.include?("general") }, result.notes.inspect
    end
    assert general.reload.archived?
    assert_equal "road_to_the_sale", Pipeline.current.key
  end

  test "dot-files in templates/ and sample/ are ignored on load, validate, install and export" do
    clear_pack_tables!
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{GENERAL_DIR}/.", dir)
      File.write(File.join(dir, "templates", ".DS_Store"), "finder junk")
      File.write(File.join(dir, "templates", "._intro.md"), "\x00\x05\x16\x07".b)
      File.write(File.join(dir, "sample", ".DS_Store"), "finder junk")
      File.write(File.join(dir, "sample", "._contacts.csv"), "\x00\x05\x16\x07".b)

      pack = Rapport::Packs::Loader.load(dir)
      assert_empty Rapport::Packs::Validator.validate(pack)
      result = Rapport::Packs::Installer.install(dir, sample: true, owner: users(:owner))
      assert result.success?, result.errors.inspect
    end

    Dir.mktmpdir do |out|
      File.write(File.join(out, ".DS_Store"), "finder junk")
      assert Rapport::Packs::Exporter.export(out).success?, "a folder holding only dot-files is treated as empty"

      # A genuinely non-empty folder is refused with exit 1 from the CLI.
      out_io = StringIO.new
      err_io = StringIO.new
      require Rails.root.join("lib/rapport/cli")
      code = Rapport::CLI.new(out: out_io, err: err_io).run([ "pack", "export", out ])
      assert_equal Rapport::CLI::ERROR, code
      assert_match(/not empty/, err_io.string)
    end
  end

  test "reinstalling leaves edited and archived templates alone and adds missing ones" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR).success?
    keys = MessageTemplate.order(:key).pluck(:key)
    edited, archived, removed = MessageTemplate.where(key: keys.first(3)).order(:key).to_a
    edited.update!(name: "Our own intro", body: "Edited {{contact.first_name}}")
    archived.archive!
    removed.delete

    result = Rapport::Packs::Installer.install(GENERAL_DIR, force: true)
    assert result.success?, result.errors.join("\n")

    assert_equal "Our own intro", edited.reload.name
    assert_equal "Edited {{contact.first_name}}", edited.body
    assert archived.reload.archived?
    assert MessageTemplate.exists?(key: removed.key), "a missing pack template is added again"
    assert_equal keys, MessageTemplate.order(:key).pluck(:key)
  end

  test "a template subject validates, installs and exports; archived templates stay out of an export" do
    clear_pack_tables!

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: demo\nversion: 1.0.0\ndescription: Demo\nformat: 1\n")
      FileUtils.mkdir_p(File.join(dir, "templates"))
      File.write(File.join(dir, "templates", "quote.md"), "---\nname: Quote\nkind: email\nsubject: Quote for {{company.name}}\n---\n\nHi {{contact.first_name}}\n")
      File.write(File.join(dir, "templates", "old.md"), "---\nname: Old\nkind: note\n---\n\nOld text\n")

      assert_empty Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert Rapport::Packs::Installer.install(dir).success?
      quote = MessageTemplate.find_by!(key: "quote")
      assert_equal "Quote for {{company.name}}", quote.subject
      assert_equal "demo", quote.pack_name
      MessageTemplate.find_by!(key: "old").archive!
      MessageTemplate.create!(name: "Hand written", kind: "message", body: "Mine")

      Dir.mktmpdir do |out|
        assert Rapport::Packs::Exporter.export(out).success?
        assert_equal File.read(File.join(dir, "templates", "quote.md")), File.read(File.join(out, "templates", "quote.md"))
        refute File.exist?(File.join(out, "templates", "old.md")), "archived templates are not exported"
        assert File.exist?(File.join(out, "templates", "hand_written.md"))
        assert_empty Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(out))
      end
    end
  end

  test "a blank or non-string template subject is refused" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: demo\nversion: 1.0.0\ndescription: Demo\nformat: 1\n")
      FileUtils.mkdir_p(File.join(dir, "templates"))
      File.write(File.join(dir, "templates", "a.md"), "---\nname: A\nkind: email\nsubject: ''\n---\n\nBody\n")
      File.write(File.join(dir, "templates", "b.md"), "---\nname: B\nkind: email\nsubject: [1, 2]\n---\n\nBody\n")
      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert errors.any? { |e| e.include?("templates/a.md: subject:") }, errors.inspect
      assert errors.any? { |e| e.include?("templates/b.md: subject:") }, errors.inspect
    end
  end
end
