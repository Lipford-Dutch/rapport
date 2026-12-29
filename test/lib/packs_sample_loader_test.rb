require "test_helper"

class PacksSampleLoaderTest < ActiveSupport::TestCase
  GENERAL_DIR = Rails.root.join("packs/general")

  def with_pack_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{GENERAL_DIR}/.", dir)
      yield Pathname(dir)
    end
  end

  test "installing samples does not publish them to webhooks or silence subsequent writes" do
    hook = Webhook.create!(name: "All events", url: "https://hooks.example.com/events")
    dir = Rails.root.join("packs/auto-dealer")
    before = Contact.count
    assert_no_difference "DomainEvent.count" do
      result = Rapport::Packs::Installer.install(dir, sample: true, owner: users(:owner))
      assert result.success?, result.errors.join("\n")
    end
    assert_operator Contact.count, :>, before
    assert_equal 0, hook.deliveries.count

    contact = Contact.create!(first_name: "Alex")
    delivery = hook.deliveries.sole
    assert_equal "contact.created", delivery.event_type
    assert_equal contact.id, delivery.domain_event.subject_id
  end

  test "adding samples to a pack already installed also skips events" do
    assert Rapport::Packs::Installer.install(GENERAL_DIR, owner: users(:owner)).success?
    assert_no_difference "DomainEvent.count" do
      result = Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, owner: users(:owner))
      assert result.success?, result.errors.join("\n")
    end
    assert Deal.exists?(external_id: "gen-d-1")
  end

  test "sample deals link to contacts and companies by external id through the importer" do
    travel_to Date.new(2027, 4, 15) do
      result = Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, force: true, owner: users(:owner))
      assert result.success?, result.errors.join("\n")

      deal = Deal.find_by!(external_id: "gen-d-1")
      assert_equal [ "gen-c-1", "gen-co-1", "proposal", users(:owner) ],
        [ deal.contact.external_id, deal.company.external_id, deal.stage.key, deal.owner ]
      assert_equal Date.new(2027, 4, 29), deal.expected_close_on
      assert_empty deal.custom_values
      assert_equal %w[design], Company.find_by!(external_id: "gen-co-1").tag_names
    end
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

  test "normal CSV import does not accept relative-date syntax like today+7" do
    csv = Rapport::Importer::CsvFile.parse("external_id,name,contact_external_id,expected_close_on\nd-rel,Relative test,cont-maya,today+7\n")
    mapping = Rapport::Importer::Mapping.guess("Deal", csv.headers)
    report = Rapport::Importer::Runner.new(csv, mapping, user: users(:owner)).call
    assert_not report.ok?
    assert report.error_lines.any? { |line| line.include?("must be a valid date") }, report.error_lines.inspect
  end

  test "both packs' samples populate Today, activities, stage conversion and every saved view on a frozen clock" do
    %w[general auto-dealer].each do |pack_name|
      Task.delete_all
      Activity.delete_all
      DealStageChange.delete_all
      Deal.delete_all
      Contact.delete_all
      Company.delete_all
      Stage.delete_all
      Pipeline.delete_all
      CustomField.delete_all
      SavedView.delete_all
      MessageTemplate.delete_all
      ScheduleRun.delete_all
      TaskSchedule.delete_all
      InstalledPack.delete_all
      Current.clear_custom_fields_cache

      owner = users(:owner)
      travel_to Time.zone.local(2027, 6, 15, 10, 0, 0) do
        today = Date.current
        result = Rapport::Packs::Installer.install(Rails.root.join("packs", pack_name), sample: true, primary: true, owner: owner)
        assert result.success?, "#{pack_name}: #{result.errors.join("\n")}"

        # Today has overdue, due-today and upcoming tasks spread over deals and contacts
        assert Task.overdue(today).exists?, "#{pack_name}: expected overdue tasks"
        assert Task.open.exists?(due_on: today), "#{pack_name}: expected tasks due today"
        assert Task.open.where("due_on > ?", today).exists?, "#{pack_name}: expected upcoming tasks"
        assert_equal %w[Contact Deal], Task.open.where.not(subject_type: nil).distinct.pluck(:subject_type).sort,
          "#{pack_name}: expected tasks on both contacts and deals"

        # Member-written timeline entries of every kind
        kinds = Activity.where(system_entry: false).distinct.pluck(:kind).sort
        assert_equal Activity::KINDS.sort, kinds, "#{pack_name}: expected all activity kinds"

        # Stage conversion report shows real conversion and multi-day stays from DealStageChange history
        summary = Rapport::Reports::Summary.new(pipeline: Pipeline.current, range: "90d", today: today)
        assert summary.conversion_any?, "#{pack_name}: expected stage conversion data"
        assert summary.conversion_rows.any? { |row| row.reached.positive? && row.moved_on.positive? && row.rate.to_f.positive? },
          "#{pack_name}: expected at least one stage with positive conversion rate"
        assert summary.conversion_rows.any? { |row| row.seconds && row.seconds >= 1.day },
          "#{pack_name}: expected average stage stay of at least 1 day in conversion report"

        # Stage-change timestamps, system move entries and deal created_at agree and are oldest-first
        multi_stage = Deal.open.active.find { |d| d.stage_changes.count > 1 }
        assert multi_stage, "#{pack_name}: expected at least one multi-stage deal"
        change_times = multi_stage.stage_changes.in_order.pluck(:changed_at)
        assert_equal change_times.sort, change_times
        assert_operator change_times.last - change_times.first, :>=, 1.day
        assert_equal change_times.first, multi_stage.created_at
        move_times = Activity.where(subject: multi_stage, system_entry: true).where("body LIKE 'Moved from %'").order(:id).pluck(:occurred_at)
        assert_equal change_times.drop(1), move_times

        # At least three open deals are rotting and at least one open deal is not
        rotting = Deal.rotting(today).count
        open_count = Deal.open.active.count
        assert_operator rotting, :>=, 3, "#{pack_name}: expected at least 3 rotting deals, got #{rotting}"
        assert_operator rotting, :<, open_count, "#{pack_name}: expected some open deals not rotting (#{rotting}/#{open_count})"

        # Every saved view of the pack returns rows on its own sample
        SavedView.where(pack_name: pack_name).find_each do |view|
          count = Rapport::Views::Query.from_view(view, user: owner).relation.count
          assert_operator count, :>, 0, "#{pack_name}: saved view #{view.record_type}/#{view.key} (#{view.name}) returned 0 rows"
        end
      end
    end
  end
end
