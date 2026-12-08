require "test_helper"
require "tmpdir"

# schedules.yml: validated with file and key paths, installed only when
# missing, previewed and exported back in the same canonical form.
class PacksSchedulesTest < ActiveSupport::TestCase
  PACK_YML = "---\nname: cadence-test\nversion: 1.0.0\ndescription: Test\nformat: 1\n"
  TEMPLATE = "---\nname: Day one\nkind: email\n---\n\nHello {{contact.first_name}}\n"

  def write_pack(dir, schedules)
    File.write(File.join(dir, "pack.yml"), PACK_YML)
    FileUtils.mkdir_p(File.join(dir, "templates"))
    File.write(File.join(dir, "templates/day-one.md"), TEMPLATE)
    File.write(File.join(dir, "schedules.yml"), schedules)
  end

  test "reports every schedule error with its file and key path" do
    Dir.mktmpdir do |dir|
      write_pack(dir, <<~YAML)
        ---
        - key: Bad Key
          name: ""
          start: on_moved
          steps: []
        - key: fine
          name: Fine
          start: manual
          color: red
          steps:
          - day: -1
            title: Too early
          - day: 2
            title: ""
          - day: 3
            title: Unknown template
            template: nowhere
          - day: 4
            title: Extra key
            when: later
        - key: fine
          name: Duplicate
          start: on_won
          steps:
          - day: 1
            title: Ok
            template: day-one
      YAML

      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      expected = [
        "schedules.yml: [0].key: must use lowercase letters, numbers, hyphens, or underscores, starting with a letter",
        "schedules.yml: [0].name: is required and must be a non-empty string",
        "schedules.yml: [0].start: must be one of manual, on_won, on_lost",
        "schedules.yml: [0].steps: must be a non-empty list",
        "schedules.yml: [1].color: unknown key",
        "schedules.yml: [1].steps[0].day: must be a whole number from 0 to #{TaskSchedule::MAX_DAY}",
        "schedules.yml: [1].steps[1].title: is required and must be a non-empty string",
        "schedules.yml: [1].steps[2].template: unknown template \"nowhere\" (not in this pack's templates/)",
        "schedules.yml: [1].steps[3].when: unknown key",
        "schedules.yml: [2].key: duplicate schedule key \"fine\""
      ]
      assert_equal expected.sort, errors.sort
    end
  end

  test "a step may name a template already installed when checked against the database" do
    Dir.mktmpdir do |dir|
      write_pack(dir, "---\n- key: later\n  name: Later\n  start: manual\n  steps:\n  - day: 1\n    title: Follow up\n    template: intro_email\n")
      pack = Rapport::Packs::Loader.load(dir)
      assert_equal 1, Rapport::Packs::Validator.validate(pack).size
      assert_empty Rapport::Packs::Validator.validate(pack, check_db: true)
    end
  end

  test "schedules.yml must be a list" do
    Dir.mktmpdir do |dir|
      write_pack(dir, "---\nkey: x\n")
      assert_includes Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir)), "schedules.yml: must be a YAML list"
    end
  end

  test "installs missing schedules only, leaves edited ones alone, and exports them back byte for byte" do
    yaml = <<~YAML
      ---
      - key: welcome
        name: Welcome
        start: manual
        steps:
        - day: 0
          title: Say hello
          template: day-one
        - day: 7
          title: 'Check in: how is it going?'
      - key: after-win
        name: After a win
        start: on_won
        steps:
        - day: 1
          title: Thank them
    YAML
    Dir.mktmpdir do |dir|
      write_pack(dir, yaml)
      pack = Rapport::Packs::Loader.load(dir)
      assert_equal 2, pack.schedule_count

      result = Rapport::Packs::Installer.install(dir)
      assert result.success?, result.errors.join("\n")
      welcome = TaskSchedule.find_by!(key: "welcome")
      assert_equal "cadence-test", welcome.pack_name
      assert_equal [ { "day" => 0, "title" => "Say hello", "template" => "day-one" }, { "day" => 7, "title" => "Check in: how is it going?" } ], welcome.steps
      assert_equal "on_won", TaskSchedule.find_by!(key: "after-win").start_trigger

      welcome.update!(name: "Welcome (ours)")
      File.write(File.join(dir, "pack.yml"), PACK_YML.sub("1.0.0", "1.1.0"))
      assert Rapport::Packs::Installer.install(dir).success?
      assert_equal "Welcome (ours)", welcome.reload.name
      assert_equal 2, TaskSchedule.count

      welcome.update!(name: "Welcome")
      Dir.mktmpdir do |out|
        export = Rapport::Packs::Exporter.export(out, force: true)
        assert export.success?
        assert_equal yaml, File.read(File.join(out, "schedules.yml"))
      end
    end
  end

  test "export leaves out archived schedules and drops a step's template the export leaves out" do
    TaskSchedule.create!(key: "gone", name: "Gone", steps: [ { "day" => 1, "title" => "x" } ]).archive!
    TaskSchedule.create!(key: "keep", name: "Keep", steps: [ { "day" => 2, "title" => "Call", "template" => "follow_up" } ])
    message_templates(:follow_up).archive!

    Dir.mktmpdir do |out|
      export = Rapport::Packs::Exporter.export(out, force: true)
      assert export.success?
      written = File.read(File.join(out, "schedules.yml"))
      assert_equal "---\n- key: keep\n  name: Keep\n  start: manual\n  steps:\n  - day: 2\n    title: Call\n", written
      assert(export.notes.any? { |n| n.include?("without the template \"follow_up\"") })
      assert_empty Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(out))
    end
  end
end
