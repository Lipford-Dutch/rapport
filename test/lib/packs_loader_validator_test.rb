require "test_helper"
require "tmpdir"
require "fileutils"

class PacksLoaderValidatorTest < ActiveSupport::TestCase
  FIXTURES = Rails.root.join("test/fixtures/packs")

  test "general pack and valid_minimal pass validation" do
    [ Rails.root.join("packs/general"), FIXTURES.join("valid_minimal") ].each do |dir|
      pack = Rapport::Packs::Loader.load(dir)
      assert_empty Rapport::Packs::Validator.validate(pack), "Expected #{dir} to be valid"
    end
  end

  test "missing directory and missing pack.yml fail validation" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("does_not_exist"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert_equal 1, errors.size
    assert_match "does not exist", errors.first

    Dir.mktmpdir do |dir|
      empty_pack = Rapport::Packs::Loader.load(dir)
      errs = Rapport::Packs::Validator.validate(empty_pack)
      assert_includes errs, "pack.yml: file is required"
    end
  end

  test "invalid_meta reports all errors at once" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_meta"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert errors.any? { |e| e.include?("pack.yml: name:") }
    assert errors.any? { |e| e.include?("pack.yml: version:") }
    assert errors.any? { |e| e.include?("pack.yml: description:") }
    assert errors.any? { |e| e.include?("pack.yml: format:") }
    assert errors.any? { |e| e.include?("pack.yml: extra_key: unknown key") }
  end

  test "invalid_field_type names file and key path" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_field_type"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert_includes errors, "fields.yml: contact[0].type: must be one of #{CustomField::FIELD_TYPES.join(", ")}"
  end

  test "invalid_select_options requires non-empty options" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_select_options"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert errors.any? { |e| e.include?("fields.yml: contact[0].options:") }
  end

  test "invalid_pipeline reports duplicate stage keys and empty stages" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_pipeline"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert errors.any? { |e| e.include?("pipelines.yml: [0].stages[1].key: duplicate stage key") }
    assert errors.any? { |e| e.include?("pipelines.yml: [1].stages: must be a non-empty list") }
  end

  test "invalid_view reports unknown field, invalid op, and invalid sort direction" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_view"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert errors.any? { |e| e.include?("views.yml: contact[0].filters[0].field:") }
    assert errors.any? { |e| e.include?("views.yml: contact[0].filters[0].op:") }
    assert errors.any? { |e| e.include?("views.yml: contact[0].sort.direction:") }
  end

  test "invalid_template reports bad kind" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_template"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert errors.any? { |e| e.include?("templates/fax_note.md: kind:") }
  end

  test "invalid_sample reports missing external_id column" do
    pack = Rapport::Packs::Loader.load(FIXTURES.join("invalid_sample"))
    errors = Rapport::Packs::Validator.validate(pack)
    assert errors.any? { |e| e.include?("sample/contacts.csv: external_id:") }
  end

  test "loader rejects symlinks and YAML aliases or Ruby objects" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: link-test\nversion: 1.0.0\ndescription: Test\nformat: 1\n")
      File.symlink("/etc/hosts", File.join(dir, "fields.yml"))

      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("symlinks are not allowed") }
    end

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nbase: &b\n  x: 1\nname: *b\n")
      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("pack.yml: invalid YAML") }
    end

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "--- !ruby/object:Object {}\n")
      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("pack.yml: invalid YAML") }
    end
  end

  test "pack fields exceeding length limits fail validation naming file and key" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), <<~YAML)
        name: long-pack
        version: "1.0.0"
        description: #{"d" * 201}
        format: 1
      YAML
      File.write(File.join(dir, "views.yml"), <<~YAML)
        contact:
          - key: long_view
            name: #{"v" * 201}
      YAML
      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("pack.yml: description: is too long") }, errors.inspect
      assert errors.any? { |e| e.include?("views.yml: contact[0].name: is too long") }, errors.inspect
    end
  end

  test "group_by in views.yml takes a groupable core field or a custom field, and installs and exports" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: group-test\nversion: 1.0.0\ndescription: Test\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ndeal:\n- key: lead_channel\n  label: Lead channel\n  type: text\n")
      File.write(File.join(dir, "views.yml"), <<~YAML)
        ---
        deal:
        - key: by_stage
          name: By stage
          group_by: stage
        - key: by_channel
          name: By channel
          group_by: custom.lead_channel
        - key: by_value
          name: By value
          group_by: value
        - key: by_number
          name: By number
          group_by: 3
      YAML

      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert_includes errors, "views.yml: deal[2].group_by: unknown group field \"value\" for Deal"
      assert_includes errors, "views.yml: deal[3].group_by: unknown group field 3 for Deal"
      assert_equal 2, errors.size, errors.join("\n")

      File.write(File.join(dir, "views.yml"), "---\ndeal:\n- key: by_channel\n  name: By channel\n  group_by: custom.lead_channel\n")
      result = Rapport::Packs::Installer.install(dir)
      assert result.success?, result.errors.join("\n")
      assert_equal "custom.lead_channel", SavedView.find_by!(key: "by_channel").group_by

      Dir.mktmpdir do |out|
        assert Rapport::Packs::Exporter.export(out, force: true).success?
        assert_match(/key: by_channel\n  name: By channel\n  group_by: custom.lead_channel\n/, File.read(File.join(out, "views.yml")))
      end
    end
  end

  test "loader refuses non-UTF-8 YAML or templates and deeply nested YAML with errors, and strips UTF-8 BOM" do
    # Non-UTF-8 YAML
    Dir.mktmpdir do |dir|
      File.binwrite(File.join(dir, "pack.yml"), "---\nname: bad-utf8\nversion: 1.0.0\ndescription: Jos\xE9\nformat: 1\n".b)
      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("pack.yml: invalid UTF-8") }, errors.inspect
    end

    # Non-UTF-8 template
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: bad-tpl\nversion: 1.0.0\ndescription: Test\nformat: 1\n")
      FileUtils.mkdir_p(File.join(dir, "templates"))
      File.binwrite(File.join(dir, "templates", "hello.md"), "---\nname: Hello\nkind: note\n---\n\nJos\xE9\n".b)
      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("templates/hello.md: invalid UTF-8") }, errors.inspect
    end

    # Deeply nested YAML
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: deep-yaml\nversion: 1.0.0\ndescription: Test\nformat: 1\n")
      deep = ("[" * 50) + "1" + ("]" * 50)
      File.write(File.join(dir, "fields.yml"), deep)
      pack = Rapport::Packs::Loader.load(dir)
      errors = Rapport::Packs::Validator.validate(pack)
      assert errors.any? { |e| e.include?("fields.yml:") && e.include?("nested deeper") }, errors.inspect
    end

    # UTF-8 BOM on YAML and template is stripped cleanly
    Dir.mktmpdir do |dir|
      bom = "\xEF\xBB\xBF".b
      File.binwrite(File.join(dir, "pack.yml"), bom + "---\nname: bom-ok\nversion: 1.0.0\ndescription: BOM test\nformat: 1\n".b)
      File.binwrite(File.join(dir, "fields.yml"), bom + "---\ncontact:\n- key: region\n  label: Region\n  type: text\n".b)
      FileUtils.mkdir_p(File.join(dir, "templates"))
      File.binwrite(File.join(dir, "templates", "hi.md"), bom + "---\nname: Hi\nkind: note\n---\n\nHello there\n".b)
      pack = Rapport::Packs::Loader.load(dir)
      assert_empty Rapport::Packs::Validator.validate(pack)
    end
  end

  test "validator refuses custom field keys that collide with core columns" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: core-clash\nversion: 1.0.0\ndescription: Test\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), <<~YAML)
        ---
        contact:
        - key: email
          label: Email
          type: email
        - key: first_name
          label: First
          type: text
        company:
        - key: name
          label: Name
          type: text
        deal:
        - key: value
          label: Amount
          type: currency
        - key: id
          label: ID
          type: text
      YAML

      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert errors.any? { |e| e.include?("fields.yml: contact[0].key:") && e.include?("core") }, errors.inspect
      assert errors.any? { |e| e.include?("fields.yml: contact[1].key:") && e.include?("core") }, errors.inspect
      assert errors.any? { |e| e.include?("fields.yml: company[0].key:") && e.include?("core") }, errors.inspect
      assert errors.any? { |e| e.include?("fields.yml: deal[0].key:") && e.include?("core") }, errors.inspect
      assert errors.any? { |e| e.include?("fields.yml: deal[1].key:") && e.include?("core") }, errors.inspect
    end
  end

  test "validator reports a pipeline key owned by an installed pack without check_db: true" do
    Pipeline.find_by!(key: "default").update!(pack_name: "general")

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: rival\nversion: 1.0.0\ndescription: Rival\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), "---\n- key: default\n  name: Rival\n  stages:\n  - key: s1\n    name: Stage 1\n")

      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert errors.any? { |e| e.include?("pipelines.yml: [0].key:") && e.include?("belongs to the general pack") }, errors.inspect
    end
  end

  test "validator checks pipeline primary flag is boolean and at most one pipeline is primary" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: multi\nversion: 1.0.0\ndescription: Multi\nformat: 1\n")
      File.write(File.join(dir, "pipelines.yml"), <<~YAML)
        ---
        - key: p1
          name: One
          primary: true
          stages:
          - key: s1
            name: S1
        - key: p2
          name: Two
          primary: true
          stages:
          - key: s1
            name: S1
        - key: p3
          name: Three
          primary: yes-please
          stages:
          - key: s1
            name: S1
      YAML

      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert errors.any? { |e| e.include?("pipelines.yml: [1].primary:") && e.include?("only one") }, errors.inspect
      assert errors.any? { |e| e.include?("pipelines.yml: [2].primary:") && e.include?("true or false") }, errors.inspect
    end
  end
end
