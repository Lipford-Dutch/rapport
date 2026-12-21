require "test_helper"

class RecordMergeTest < ActiveSupport::TestCase
  setup do
    Current.session = nil
    @owner = users(:owner)
    @survivor = contacts(:jordan)
    @duplicate = Contact.create!(
      first_name: "Jordan", last_name: "Ellis", email: "j.ellis@elsewhere.example", phone: "(555) 777-0199",
      notes: "Met at the spring trade fair.", tag_list: "wholesale, trade fair",
      custom_fields: { "referral_source" => "Event", "account_tier" => "Preferred" }
    )
    @duplicate.update_columns(last_activity_at: 1.day.ago)
  end

  def upload(name)
    path = file_fixture(name)
    { io: path.open, filename: path.basename.to_s }
  end

  def merge(survivor = @survivor, duplicate = @duplicate)
    RecordMerge.new(survivor: survivor, duplicate: duplicate, by: @owner).perform!
  end

  def foreign_keys_hold
    assert_empty ActiveRecord::Base.connection.select_rows("PRAGMA foreign_key_check"), "no broken foreign keys"
  end

  test "moves deals, timeline, tasks, schedules, files and tags onto the survivor and deletes the duplicate" do
    deal = Deal.create!(name: "Trade fair order", contact: @duplicate, owner: @owner, pipeline: pipelines(:default), stage: stages(:lead))
    note = @duplicate.activities.create!(kind: "call", body: "Called about the fair booth", user: @owner)
    task = Task.create!(title: "Send fair photos", due_on: Date.current + 2, owner: @owner, subject: @duplicate)
    run = TaskSchedule.create!(name: "Fair follow-up", steps: [ { "day" => 1, "title" => "Thank them" } ])
      .start_for!(@duplicate, owner: @owner, by: @owner)
    @duplicate.files.attach(upload("welcome.txt"))
    @duplicate.avatar.attach(upload("logo.png"))

    result = merge
    hit = Rapport::Search.query("Send fair photos").sole
    assert_equal @survivor.id, hit.to_cli_hash[:subject_id]
    assert_equal "/contacts/#{@survivor.id}", hit.task_path

    assert_not Contact.exists?(@duplicate.id)
    assert_equal @survivor, deal.reload.contact
    assert_equal @survivor, note.reload.subject
    assert_equal @survivor, task.reload.subject
    assert_equal @survivor, run.reload.subject
    assert_equal [ "welcome.txt" ], @survivor.reload.files.map { |f| f.filename.to_s }
    assert_predicate @survivor, :picture?, "the survivor had no photo, so it takes the duplicate's"
    assert_equal %w[trade\ fair vip wholesale], @survivor.tag_names
    assert_equal 0, Tagging.where(taggable_type: "Contact", taggable_id: @duplicate.id).count
    assert_equal 1, result.counts[:deals]
    assert_equal 1, result.counts[:schedule_runs]
    assert_equal 2, result.counts[:files], "the file and the photo"
    assert_equal 0, Activity.where(subject_type: "Contact", subject_id: @duplicate.id).count
    assert_equal 0, Task.where(subject_type: "Contact", subject_id: @duplicate.id).count
    foreign_keys_hold
  end

  test "keeps the survivor's values, fills its blanks and writes the duplicate's differing ones into the notes" do
    @survivor.update_columns(title: nil, custom_values: @survivor.custom_values_hash.except("referral_source").merge("referral_source" => ""))
    @duplicate.update_columns(title: "Buyer", external_id: "dup-ext")

    merge
    @survivor.reload

    assert_equal "jordan@northstar.example", @survivor.email
    assert_equal "555-0141", @survivor.phone
    assert_equal "Buyer", @survivor.title, "a blank is filled"
    assert_equal "cont-jordan", @survivor.external_id, "the survivor keeps its own external ID"
    assert_equal "Event", @survivor.raw_custom_value("referral_source")
    assert_equal "Preferred", @survivor.raw_custom_value("account_tier")
    assert @survivor.notes.start_with?("Prefers morning calls.\n\n--- Merged from contact ##{@duplicate.id}, Jordan Ellis (")
    assert_includes @survivor.notes, "Email: j.ellis@elsewhere.example"
    assert_includes @survivor.notes, "Phone: (555) 777-0199"
    assert_includes @survivor.notes, "External ID: dup-ext"
    assert_includes @survivor.notes, "Met at the spring trade fair."
    assert_not_includes @survivor.notes, "Name:", "the same name is not repeated"
  end

  test "a blank external ID is taken from the duplicate, which lets go of it first" do
    @survivor.update_columns(external_id: nil)
    @duplicate.update_columns(external_id: "dup-ext")
    merge
    assert_equal "dup-ext", @survivor.reload.external_id
  end

  test "last activity is the later of the two" do
    later = Time.zone.parse("2026-12-01 10:00")
    @duplicate.activities.create!(kind: "call", body: "Later call", user: @owner, occurred_at: later)
    merge
    assert_equal later, @survivor.reload.last_activity_at
  end

  test "notes the survivor already holds are not added twice, and nothing new adds no heading" do
    twin = Contact.create!(first_name: "Jordan", last_name: "Ellis", email: "jordan@northstar.example", notes: "Prefers morning calls.")
    merge(@survivor, twin)
    assert_equal "Prefers morning calls.", @survivor.reload.notes
  end

  test "a picture the survivor does not need is kept as a file" do
    @survivor.avatar.attach(upload("photo.jpg"))
    @duplicate.avatar.attach(upload("logo.png"))
    merge
    @survivor.reload
    assert_equal "photo.jpg", @survivor.avatar.filename.to_s
    assert_equal [ "logo.png" ], @survivor.files.map { |f| f.filename.to_s }
  end

  test "pinned entries stay within the cap: the survivor's first" do
    3.times { |i| @survivor.activities.create!(kind: "note", body: "Survivor pin #{i}", user: @owner).pin! }
    dup_pin = @duplicate.activities.create!(kind: "note", body: "Duplicate pin", user: @owner)
    dup_pin.pin!
    merge
    assert_equal 3, Activity.where(subject: @survivor).where.not(pinned_at: nil).count
    assert_not dup_pin.reload.pinned?
    assert_equal @survivor, dup_pin.subject
  end

  test "records one system entry and one merged event, and no per-record events" do
    Deal.create!(name: "Fair order", contact: @duplicate, owner: @owner, pipeline: pipelines(:default), stage: stages(:lead))
    before = DomainEvent.maximum(:id).to_i

    merge

    events = DomainEvent.where("id > ?", before)
    assert_equal [ "contact.merged" ], events.pluck(:event_type)
    event = events.first
    assert_equal [ "Contact", @survivor.id ], [ event.subject_type, event.subject_id ]
    assert_equal @duplicate.id, event.payload.dig("merged", "id")
    assert_equal "j.ellis@elsewhere.example", event.payload.dig("merged", "email")
    assert_equal 1, event.payload.dig("moved", "deals")
    assert_equal [ "trade fair" ], event.payload["tags_added"]
    assert_equal @owner, event.actor

    entry = @survivor.activities.where(system_entry: true).first
    assert_match(/\AMerged Jordan Ellis \(contact ##{@duplicate.id}\) into this contact: moved 1 deal; added 1 tag\.\z/, entry.body)
  end

  test "search finds the survivor by every merged email, phone and tag, and never the duplicate, as a rebuild would" do
    Rapport::Search.rebuild!
    assert_equal [ @duplicate.id ], Rapport::Search.query("j.ellis@elsewhere.example").map(&:record_id)
    merge
    ids = ->(q) { Rapport::Search.query(q).select { |r| r.record_type == "Contact" }.map(&:record_id) }

    [ "j.ellis@elsewhere.example", "5557770199", "trade fair", "spring trade fair" ].each do |q|
      assert_equal [ @survivor.id ], ids.call(q), q
    end
    rows = -> { ActiveRecord::Base.connection.select_rows("SELECT record_type, record_id, title, body, keys FROM search_entries ORDER BY rowid") }
    live = rows.call
    assert_not live.any? { |type, id| type == "Contact" && id.to_i == @duplicate.id }
    Rapport::Search.rebuild!
    assert_equal rows.call, live
  end

  test "a company merge moves its contacts and deals and reindexes them under the survivor's name" do
    survivor = companies(:northstar)
    duplicate = Company.create!(name: "North Star Supply Co", website: "https://northstar-supply.example", tag_list: "partner, east")
    person = Contact.create!(first_name: "Riley", company: duplicate)
    deal = Deal.create!(name: "Co order", contact: person, company: duplicate, owner: @owner, pipeline: pipelines(:default), stage: stages(:lead))
    duplicate.activities.create!(kind: "note", body: "Logged on the co", user: @owner)

    merge(survivor, duplicate)

    assert_not Company.exists?(duplicate.id)
    assert_equal survivor, person.reload.company
    assert_equal survivor, deal.reload.company
    assert_equal %w[east partner], survivor.reload.tag_names
    assert_includes survivor.notes, "Name: North Star Supply Co"
    assert_includes survivor.notes, "Website: https://northstar-supply.example"
    assert_equal [ "company.merged" ], DomainEvent.where(subject_type: "Company", subject_id: survivor.id).last(1).map(&:event_type)
    contact_body = ActiveRecord::Base.connection.select_value("SELECT body FROM search_entries WHERE record_type = 'Contact' AND record_id = #{person.id}")
    assert_includes contact_body, "Northstar Supply"
    foreign_keys_hold
  end

  test "refuses a self-merge, another kind and an unsaved record" do
    assert_raises(RecordMerge::Invalid, match: /into itself/) { merge(@survivor, Contact.find(@survivor.id)) }
    assert_raises(RecordMerge::Invalid, match: /only be merged into another contact/) { merge(@survivor, companies(:harbor)) }
    assert_raises(RecordMerge::Invalid, match: /Only contacts and companies/) { merge(deals(:renewal), deals(:spring_order)) }
    assert_raises(RecordMerge::Invalid, match: /saved/) { merge(@survivor, Contact.new(first_name: "X")) }
  end

  test "a failure part way leaves everything where it was" do
    deal = Deal.create!(name: "Fair order", contact: @duplicate, owner: @owner, pipeline: pipelines(:default), stage: stages(:lead))
    note = @duplicate.activities.create!(kind: "note", body: "Keep me", user: @owner)
    @duplicate.files.attach(upload("welcome.txt"))
    before_events = DomainEvent.count
    survivor_notes = @survivor.notes

    merger = RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: @owner)
    duplicate = @duplicate
    merger.define_singleton_method(:destroy_duplicate!) { raise ActiveRecord::RecordNotDestroyed.new("disk full", duplicate) }
    assert_raises(RecordMerge::Invalid) { merger.perform! }

    assert Contact.exists?(@duplicate.id)
    assert_equal @duplicate.id, deal.reload.contact_id
    assert_equal @duplicate.id, note.reload.subject_id
    assert_equal 1, Contact.find(@duplicate.id).files.count
    assert_equal %w[trade\ fair wholesale], Contact.find(@duplicate.id).tag_names
    assert_equal survivor_notes, @survivor.reload.notes
    assert_equal %w[vip wholesale], @survivor.tag_names
    assert_equal before_events, DomainEvent.count
    assert_equal 0, @survivor.activities.where(system_entry: true).count
  end

  test "a survivor that fails validation rolls the merge back with the reason" do
    @duplicate.update_columns(notes: "x" * (ApplicationRecord::LONG_TEXT_MAX - 10))
    assert_raises(RecordMerge::Invalid, match: /Notes is too long|character limit/) { merge }
    assert Contact.exists?(@duplicate.id)
  end

  test "stopping duplicate follow-up schedule when survivor already runs the same one" do
    schedule = TaskSchedule.create!(
      name: "New lead cadence",
      steps: [ { "day" => 1, "title" => "Day 1 call" }, { "day" => 3, "title" => "Day 3 follow-up" } ]
    )
    survivor_run = schedule.start_for!(@survivor, owner: @owner, by: @owner)
    dup_run = schedule.start_for!(@duplicate, owner: @owner, by: @owner)
    # Complete one of duplicate's tasks so we verify completed tasks are kept while open ones are removed
    completed_task = dup_run.tasks.ordered.first
    completed_task.complete!
    open_dup_task = dup_run.tasks.open.sole

    preview = RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: @owner).preview
    assert_equal 1, preview.stopped_schedules.size
    assert_equal "New lead cadence", preview.stopped_schedules.first.schedule_name
    assert_equal 1, preview.stopped_schedules.first.open_tasks
    assert_equal 1, preview.counts[:tasks], "only the completed task moves; open task of duplicate run is removed"

    merge

    assert_equal 1, @survivor.reload.running_schedule_runs.count
    assert_equal [ survivor_run.id ], @survivor.running_schedule_runs.pluck(:id)
    assert_predicate dup_run.reload, :stopped?
    assert_not Task.exists?(open_dup_task.id), "duplicate run's open task must be removed"
    assert Task.exists?(completed_task.id), "completed task from duplicate run is kept"
    assert_equal @survivor, completed_task.reload.subject
    foreign_keys_hold
  end

  test "a copied custom value that no longer validates goes into Merged from notes instead of refusing the merge" do
    field = CustomField.create!(
      record_type: "Contact", key: "legacy_tier", label: "Legacy Tier",
      field_type: "select", options: [ "Gold", "Silver" ]
    )
    @duplicate.update!(custom_fields: { "legacy_tier" => "Silver" })
    # Remove "Silver" from the field's allowed options
    field.update!(options: [ "Gold" ])
    Current.clear_custom_fields_cache

    preview = RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: @owner).preview
    row = preview.fields.find { |f| f.key == "custom.legacy_tier" }
    assert_equal :note, row.outcome
    assert_includes preview.merged_notes, "Legacy Tier: Silver"

    merge
    @survivor.reload
    assert_nil @survivor.raw_custom_value("legacy_tier")
    assert_includes @survivor.notes, "Legacy Tier: Silver"
    assert_not Contact.exists?(@duplicate.id)
  end

  test "preview catches merged notes that would exceed the length limit" do
    @duplicate.update_columns(notes: "x" * (ApplicationRecord::LONG_TEXT_MAX - 10))
    err = assert_raises(RecordMerge::Invalid) do
      RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: @owner).preview
    end
    assert_match(/limit/i, err.message)
  end

  test "preview formats date and checkbox custom values like the rest of the app" do
    CustomField.create!(record_type: "Contact", key: "consent_on", label: "Consent Date", field_type: "date")
    CustomField.create!(record_type: "Contact", key: "opted_in", label: "Opted In", field_type: "checkbox")
    Current.clear_custom_fields_cache

    @survivor.update!(custom_fields: { "consent_on" => "2026-12-07", "opted_in" => "true" })
    @duplicate.update!(custom_fields: { "consent_on" => "2026-12-10", "opted_in" => "false" })

    preview = RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: @owner).preview
    date_row = preview.fields.find { |f| f.key == "custom.consent_on" }
    bool_row = preview.fields.find { |f| f.key == "custom.opted_in" }

    assert_equal "Dec 7, 2026", date_row.survivor_value
    assert_equal "Dec 10, 2026", date_row.duplicate_value
    assert_equal "Yes", bool_row.survivor_value
    assert_equal "No", bool_row.duplicate_value
  end

  test "survivor timeline records who merged which record as a system entry" do
    member = users(:member)
    RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: member).perform!

    entry = @survivor.activities.where(system_entry: true).first
    assert_not_nil entry
    assert_equal member, entry.user
    assert_equal true, entry.system_entry
    assert_includes entry.body, "Merged Jordan Ellis (contact ##{@duplicate.id})"
  end
end
