require "test_helper"
require "tmpdir"

# The shipped auto-dealer pack: validates, installs cleanly alone or over the
# general pack, loads its sample once, round-trips, and never asks for data the
# FTC Safeguards Rule would make the host responsible for.
class AutoDealerPackTest < ActiveSupport::TestCase
  PACK_DIR = Rails.root.join("packs/auto-dealer")
  GENERAL_DIR = Rails.root.join("packs/general")
  STAGE_KEYS = %w[lead_received contact_attempted conversation appointment_set appointment_shown
                  demo_drive write_up negotiation finance_office pending_delivery].freeze
  FORBIDDEN = /ssn|social.?security|licen[cs]e.?(number|no\b|#)|date.?of.?birth|\bdob\b|birth.?date|credit.?app|routing|account.?(number|no\b|#)|bank/i

  def clear_pack_tables!
    DealStageChange.delete_all
    Deal.delete_all
    Stage.delete_all
    Pipeline.delete_all
    CustomField.delete_all
    SavedView.delete_all
    MessageTemplate.delete_all
    Task.where.not(schedule_run_id: nil).delete_all
    ScheduleRun.delete_all
    TaskSchedule.delete_all
    InstalledPack.delete_all
    Current.clear_custom_fields_cache
  end

  def pack
    Rapport::Packs::Loader.load(PACK_DIR)
  end

  test "the pack validates" do
    assert_empty Rapport::Packs::Validator.validate(pack, check_db: true)
  end

  test "installs into an empty database with its own ten-stage pipeline and round-trips byte for byte" do
    clear_pack_tables!
    result = Rapport::Packs::Installer.install(PACK_DIR)
    assert result.success?, result.errors.join("\n")

    pipeline = Pipeline.current
    assert_equal [ "road_to_the_sale", "auto-dealer" ], [ pipeline.key, pipeline.pack_name ]
    assert_equal STAGE_KEYS, pipeline.stages.map(&:key)
    assert_equal 38, CustomField.count
    assert_equal 16, SavedView.count
    assert_equal 19, MessageTemplate.count
    assert_equal %w[unsold sold], TaskSchedule.ordered.pluck(:key)

    Dir.mktmpdir do |out|
      assert Rapport::Packs::Exporter.export(out).success?
      %w[pack.yml pipelines.yml fields.yml views.yml schedules.yml].each do |name|
        assert_equal File.read(PACK_DIR.join(name)), File.read(File.join(out, name)), "#{name} did not round-trip"
      end
    end
  end

  test "installs beside the general pack in a pipeline of its own, removing nothing" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(GENERAL_DIR, sample: true, owner: users(:owner)).success?
    general = Pipeline.find_by!(key: "default")
    before = {
      stages: general.stages.pluck(:key, :position),
      fields: CustomField.pluck(:record_type, :key),
      views: SavedView.pluck(:record_type, :key),
      templates: MessageTemplate.pluck(:key),
      deals: Deal.pluck(:id, :stage_id, :updated_at)
    }
    contacts = Contact.count

    result = Rapport::Packs::Installer.install(PACK_DIR)
    assert result.success?, result.errors.join("\n")

    assert_equal before[:stages], general.stages.reload.pluck(:key, :position)
    assert_empty before[:fields] - CustomField.pluck(:record_type, :key)
    assert_empty before[:views] - SavedView.pluck(:record_type, :key)
    assert_empty before[:templates] - MessageTemplate.pluck(:key)
    assert_equal before[:deals], Deal.pluck(:id, :stage_id, :updated_at)
    assert_equal contacts, Contact.count
    assert_equal %w[default road_to_the_sale], Pipeline.ordered.pluck(:key)
    assert_equal general, Pipeline.current, "without --primary the general pipeline stays the main one"
    assert_equal STAGE_KEYS, Pipeline.find_by!(key: "road_to_the_sale").stages.map(&:key)

    again = Rapport::Packs::Installer.install(PACK_DIR, primary: true)
    assert again.success?
    assert_not again.unchanged?, "making it primary is a change"
    assert_equal "road_to_the_sale", Pipeline.current.key
    assert general.reload.active?
  end

  test "the sample fills every stage, closes some deals with reasons, and loads once" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(PACK_DIR, sample: true, owner: users(:owner)).success?
    sample_deals = Deal.where("deals.external_id LIKE 'ad-%'")
    counts = { companies: Company.where("external_id LIKE 'ad-%'").count,
               contacts: Contact.where("external_id LIKE 'ad-%'").count,
               deals: sample_deals.count }

    assert_operator counts[:companies], :>=, 10
    assert_operator counts[:contacts], :>=, 60
    assert_operator counts[:deals], :>=, 45
    STAGE_KEYS.each do |key|
      assert sample_deals.open.joins(:stage).where(stages: { key: key }).exists?, "no open sample deal in #{key}"
    end
    assert_operator sample_deals.won.count, :>=, 5
    assert_operator sample_deals.lost.count, :>=, 5
    assert sample_deals.lost.all? { |d| d.lost_reason.present? && d.closed_at.present? && d.closed_at.to_date <= Date.current }
    assert sample_deals.won.all? { |d| d.closed_at.to_date.to_s == d.custom_values["delivered_on"] }

    activity_count = Activity.count
    task_count = Task.count
    stage_change_count = DealStageChange.count
    again = Rapport::Packs::Installer.install(PACK_DIR, sample: true, owner: users(:owner))
    assert again.success?
    assert_equal counts.values, [ Company.where("external_id LIKE 'ad-%'").count,
                                  Contact.where("external_id LIKE 'ad-%'").count, sample_deals.count ]
    assert_equal activity_count, Activity.count, "loading again logs no new wins, losses, or activities"
    assert_equal task_count, Task.count, "loading again creates no duplicate tasks"
    assert_equal stage_change_count, DealStageChange.count, "loading again writes no duplicate stage changes"
  end

  test "the manager's lost view shows the core lost reason" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(PACK_DIR, sample: true, owner: users(:owner)).success?
    view = SavedView.find_by!(record_type: "Deal", key: "lost_with_reasons")
    assert_includes view.column_list, "lost_reason"
    rows = Rapport::Views::Query.from_view(view).relation.to_a
    assert_equal Deal.lost.count, rows.size
    assert_equal rows.map(&:closed_at), rows.map(&:closed_at).sort.reverse
    assert_not CustomField.exists?(key: "lost_category")
  end

  test "no field, label, option or sample column asks for data the pack must never hold" do
    loaded = pack
    words = loaded.fields.values.flatten.flat_map { |f| [ f["key"], f["label"], f["group"], *Array(f["options"]) ] }
    words += loaded.samples.values.flat_map { |entry| entry["headers"] }
    offending = words.compact.grep(FORBIDDEN)
    assert_empty offending, "forbidden fields: #{offending.inspect}"

    # The scan itself catches the words it is meant to catch.
    %w[ssn social_security_number license_number licence_number date_of_birth dob credit_application
       routing_number account_number bank_name].each do |word|
      assert_match FORBIDDEN, word
    end
  end

  test "financing is a status only and consent is recorded per channel" do
    deal_fields = pack.fields["deal"].index_by { |f| f["key"] }
    assert_equal %w[Not\ discussed Cash Outside\ lender Submitted\ elsewhere Approved Declined],
                 deal_fields.fetch("financing_status")["options"]
    contact_fields = pack.fields["contact"].index_by { |f| f["key"] }
    %w[call text].each do |channel|
      assert_equal %w[yes no unknown], contact_fields.fetch("#{channel}_consent")["options"]
      assert_equal "date", contact_fields.fetch("#{channel}_consent_on")["type"]
      assert_equal "text", contact_fields.fetch("#{channel}_consent_source")["type"]
    end
  end

  test "sample records are invented: example emails, 555-01xx phones, no VINs" do
    samples = pack.samples
    contacts = samples.fetch("contacts.csv")["rows"]
    assert contacts.all? { |r| r["email"].to_s.end_with?("@example.com") }
    rows = contacts + samples.fetch("companies.csv")["rows"]
    assert rows.all? { |r| r["phone"].to_s.match?(/\A555-01\d\d\z/) }
    deals = samples.fetch("deals.csv")["rows"]
    assert deals.all? { |r| r["custom.vin"].blank? }
    assert deals.all? { |r| r["custom.stock_number"].to_s.start_with?("LM-") }
  end

  test "every text template ends with an opt-out line and the provenance is stated" do
    texts = Dir[PACK_DIR.join("templates/*.md")].select { |f| File.read(f).match?(/^kind: message$/) }
    assert_operator texts.size, :>=, 5
    texts.each { |f| assert_match(/Reply STOP to opt out\.\s*\z/, File.read(f), File.basename(f)) }

    assert_match(/not from a dealership/, pack.meta["source_note"])
    readme = File.read(PACK_DIR.join("README.md"))
    assert_match(/built\s+from published sources, not from a dealership/, readme.lines.first(6).join)
    sources = File.read(PACK_DIR.join("SOURCES.md"))
    assert_match(/fetched and read on\s+\*\*\d{4}-\d{2}-\d{2}\*\*/, sources)
  end

  test "follow-up schedules: unsold by hand on the proposal's days, sold when a deal is won" do
    clear_pack_tables!
    assert Rapport::Packs::Installer.install(PACK_DIR, sample: true, owner: users(:owner)).success?

    unsold = TaskSchedule.find_by!(key: "unsold")
    sold = TaskSchedule.find_by!(key: "sold")
    assert_equal [ "manual", "on_won" ], [ unsold.start_trigger, sold.start_trigger ]
    assert_equal [ 1, 2, 3, 7, 14, 30, 60, 90 ], unsold.step_list.map { |s| s["day"] }
    assert_equal [ 1, 3, 7, 30, 60, 90 ], sold.step_list.map { |s| s["day"] }
    keys = MessageTemplate.pluck(:key)
    (unsold.step_list + sold.step_list).each { |step| assert_includes keys, step["template"] }

    # The sample's won deals are history: loading them starts nothing.
    assert_equal 0, ScheduleRun.count

    deal = Deal.open.joins(:pipeline).where(pipelines: { key: "road_to_the_sale" }).first
    travel_to Date.new(2026, 12, 8) do
      deal.win!(by: users(:owner))
    end
    tasks = deal.tasks.where.not(schedule_run_id: nil).order(:due_on)
    assert_equal 6, tasks.size
    assert_equal Date.new(2026, 12, 9), tasks.first.due_on
    assert_equal "sold-day-1", tasks.first.template_key
  end
end
