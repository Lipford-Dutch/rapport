require "test_helper"

class RecordEraseTest < ActiveSupport::TestCase
  setup do
    Current.session = nil
    @owner = users(:owner)
    @member = users(:member)
    Rapport::Search.rebuild!
  end

  def upload(name)
    path = file_fixture(name)
    { io: path.open, filename: path.basename.to_s }
  end

  def foreign_keys_hold
    assert_empty ActiveRecord::Base.connection.select_rows("PRAGMA foreign_key_check"), "no broken foreign keys"
  end

  def create_link_connection
    LinkConnection.create!(
      public_id: "conn_#{SecureRandom.hex(8)}",
      role: "initiator",
      peer_app: "cairn",
      peer_version: "1.0",
      peer_instance_id: "inst_#{SecureRandom.hex(10)}",
      peer_origin: "https://cairn.example",
      local_origin: "https://rapport.example",
      status: "active",
      inbound_token_digest: SecureRandom.hex(32)
    )
  end

  test "erasing a contact unlinks deals, deletes its own data, purges files, cleans search, and emits minimal non-PII event" do
    contact = Contact.create!(
      first_name: "Elena", last_name: "Vance", email: "elena.vance@privacy.example",
      phone: "555-888-1234", notes: "Confidential GDPR request notes", tag_list: "vip, privacy"
    )
    deal = Deal.create!(
      name: "Vance Kitchen Refit", contact: contact, company: companies(:northstar),
      owner: @owner, pipeline: pipelines(:default), stage: stages(:lead)
    )
    activity = contact.activities.create!(kind: "call", body: "UniqueEraseCallPhrase991", user: @owner)
    task = Task.create!(title: "UniqueEraseTaskPhrase992", due_on: Date.current + 1, owner: @owner, subject: contact)
    run = TaskSchedule.create!(name: "Erase follow-up", steps: [ { "day" => 1, "title" => "UniqueScheduleTask993" } ])
      .start_for!(contact, owner: @owner, by: @owner)
    contact.files.attach(upload("welcome.txt"))
    contact.avatar.attach(upload("logo.png"))
    blob_ids = ActiveStorage::Attachment.where(record: contact).pluck(:blob_id)
    assert_equal 2, blob_ids.size

    preview = RecordErase.new(record: contact, by: @owner).preview
    assert_equal "DELETE Elena Vance", preview.expected_confirmation
    assert_equal 1, preview.unlinked[:deals]
    assert_equal 2, preview.deleted[:activities] # 1 call + 1 schedule start system entry
    assert_equal 2, preview.deleted[:tasks] # 1 direct + 1 from schedule
    assert_equal 1, preview.deleted[:schedule_runs]
    assert_equal 2, preview.deleted[:taggings]
    assert_equal 2, preview.deleted[:files]

    result = RecordErase.new(record: contact, by: @owner).perform!(confirmation: "  delete elena vance  ")

    assert_equal "Contact", result.record_type
    assert_equal contact.id, result.record_id
    assert_not Contact.exists?(contact.id)

    # Deal is preserved and safely unlinked
    assert Deal.exists?(deal.id)
    assert_nil deal.reload.contact_id
    assert_equal companies(:northstar).id, deal.company_id

    # Owned associations are deleted
    assert_not Activity.exists?(activity.id)
    assert_not Task.exists?(task.id)
    assert_not ScheduleRun.exists?(run.id)
    assert_equal 0, Activity.where(subject_type: "Contact", subject_id: contact.id).count
    assert_equal 0, Task.where(subject_type: "Contact", subject_id: contact.id).count
    assert_equal 0, Tagging.where(taggable_type: "Contact", taggable_id: contact.id).count
    assert_equal 0, ActiveStorage::Attachment.where(record_type: "Contact", record_id: contact.id).count
    assert_equal 0, ActiveStorage::Blob.where(id: blob_ids).count, "orphaned blobs should be purged"

    # Search entries cleaned and deal reindexed without erased contact's name
    assert_empty Rapport::Search.query("elena.vance@privacy.example")
    assert_empty Rapport::Search.query("Elena Vance")
    assert_empty Rapport::Search.query("UniqueEraseCallPhrase991")
    assert_empty Rapport::Search.query("UniqueEraseTaskPhrase992")
    assert_empty Rapport::Search.query("UniqueScheduleTask993")
    assert_includes Rapport::Search.query("Vance Kitchen Refit").map(&:record_id), deal.id

    # Minimal non-PII DomainEvent emitted
    event = DomainEvent.where(event_type: "contact.erased", subject_id: contact.id).last
    assert_not_nil event
    assert_equal "Contact", event.subject_type
    assert_equal @owner, event.actor
    assert_equal({ "id" => contact.id, "record_type" => "Contact", "erased_by_id" => @owner.id }, event.payload)
    assert_not_includes event.payload.to_json, "Elena"
    assert_not_includes event.payload.to_json, "privacy.example"

    foreign_keys_hold
  end

  test "erasing a company unlinks contacts and deals, deletes its own data, reindexes children, and leaves FK clean" do
    company = Company.create!(
      name: "Zephyr Widgets LLC", website: "https://zephyrwidgets.example",
      phone: "555-999-0001", notes: "Confidential company notes", tag_list: "partner"
    )
    contact = Contact.create!(first_name: "Sam", last_name: "Rivera", company: company)
    deal = Deal.create!(
      name: "Widget Supply Contract", contact: contact, company: company,
      owner: @owner, pipeline: pipelines(:default), stage: stages(:lead)
    )
    company.activities.create!(kind: "note", body: "ZephyrCompanyNote771", user: @owner)
    Task.create!(title: "ZephyrCompanyTask772", due_on: Date.current + 1, owner: @owner, subject: company)
    conn = create_link_connection
    LinkedRecord.create!(
      link_connection: conn, subject: company, remote_app: "cairn",
      remote_type: "project", remote_id: "proj_99", remote_url: "https://cairn.example/projects/proj_99"
    )
    company.files.attach(upload("welcome.txt"))
    company.logo.attach(upload("logo.png"))
    blob_ids = ActiveStorage::Attachment.where(record: company).pluck(:blob_id)

    # Before erase, searching the company name finds both the contact and deal
    assert_includes Rapport::Search.query("Zephyr Widgets").map { |r| [ r.record_type, r.record_id ] }, [ "Contact", contact.id ]
    assert_includes Rapport::Search.query("Zephyr Widgets").map { |r| [ r.record_type, r.record_id ] }, [ "Deal", deal.id ]

    result = RecordErase.new(record: company, by: @owner).perform!(confirmation: "DELETE Zephyr Widgets LLC")

    assert_equal 1, result.unlinked[:contacts]
    assert_equal 1, result.unlinked[:deals]
    assert_equal 1, result.deleted[:linked_records]
    assert_equal 2, result.deleted[:files]

    assert_not Company.exists?(company.id)
    assert Contact.exists?(contact.id)
    assert_nil contact.reload.company_id
    assert Deal.exists?(deal.id)
    assert_nil deal.reload.company_id
    assert_equal 0, LinkedRecord.where(subject_type: "Company", subject_id: company.id).count
    assert_equal 0, ActiveStorage::Blob.where(id: blob_ids).count

    # Search no longer returns the company or its unlinked children for "Zephyr Widgets"
    assert_empty Rapport::Search.query("Zephyr Widgets")
    assert_empty Rapport::Search.query("ZephyrCompanyNote771")
    assert_empty Rapport::Search.query("ZephyrCompanyTask772")
    # Unlinked contact and deal are still searchable by their own names
    assert_includes Rapport::Search.query("Sam Rivera").map(&:record_id), contact.id
    assert_includes Rapport::Search.query("Widget Supply Contract").map(&:record_id), deal.id

    event = DomainEvent.where(event_type: "company.erased", subject_id: company.id).last
    assert_equal({ "id" => company.id, "record_type" => "Company", "erased_by_id" => @owner.id }, event.payload)

    foreign_keys_hold
  end

  test "erasing a deal deletes its stage changes, activities, tasks, schedules, links, tags and files while keeping contact and company" do
    contact = contacts(:jordan)
    company = companies(:northstar)
    deal = Deal.create!(
      name: "Autumn Fleet Renewal", contact: contact, company: company,
      owner: @owner, pipeline: pipelines(:default), stage: stages(:lead), tag_list: "fleet"
    )
    deal.advance!(by: @owner)
    deal.activities.create!(kind: "call", body: "DealEraseCallPhrase551", user: @owner)
    Task.create!(title: "DealEraseTaskPhrase552", due_on: Date.current + 1, owner: @owner, subject: deal)
    TaskSchedule.create!(name: "Deal erase cadence", steps: [ { "day" => 2, "title" => "Check in" } ])
      .start_for!(deal, owner: @owner, by: @owner)
    conn = create_link_connection
    LinkedRecord.create!(
      link_connection: conn, subject: deal, remote_app: "cairn",
      remote_type: "project", remote_id: "proj_55", remote_url: "https://cairn.example/projects/proj_55"
    )
    deal.files.attach(upload("welcome.txt"))
    blob_ids = ActiveStorage::Attachment.where(record: deal).pluck(:blob_id)

    result = RecordErase.new(record: deal, by: @owner).perform!(confirmation: "DELETE Autumn Fleet Renewal")

    assert_equal({}, result.unlinked)
    assert_not Deal.exists?(deal.id)
    assert Contact.exists?(contact.id)
    assert Company.exists?(company.id)
    assert_equal 0, DealStageChange.where(deal_id: deal.id).count
    assert_equal 0, Activity.where(subject_type: "Deal", subject_id: deal.id).count
    assert_equal 0, Task.where(subject_type: "Deal", subject_id: deal.id).count
    assert_equal 0, ScheduleRun.where(subject_type: "Deal", subject_id: deal.id).count
    assert_equal 0, LinkedRecord.where(subject_type: "Deal", subject_id: deal.id).count
    assert_equal 0, ActiveStorage::Blob.where(id: blob_ids).count
    assert_empty Rapport::Search.query("Autumn Fleet Renewal")
    assert_empty Rapport::Search.query("DealEraseCallPhrase551")
    assert_empty Rapport::Search.query("DealEraseTaskPhrase552")

    event = DomainEvent.where(event_type: "deal.erased", subject_id: deal.id).last
    assert_equal({ "id" => deal.id, "record_type" => "Deal", "erased_by_id" => @owner.id }, event.payload)

    foreign_keys_hold
  end

  test "refuses non-owners, deactivated owners, and nil actors" do
    contact = contacts(:jordan)

    assert_raises(RecordErase::Forbidden) { RecordErase.new(record: contact, by: @member).preview }
    assert_raises(RecordErase::Forbidden) { RecordErase.new(record: contact, by: @member).perform!(confirmation: "DELETE Jordan Ellis") }
    assert_raises(RecordErase::Forbidden) { RecordErase.new(record: contact, by: nil).perform!(confirmation: "DELETE Jordan Ellis") }

    inactive_owner = User.create!(name: "Old Owner", email_address: "old-owner@example.com", password: "password123", role: "owner", deactivated_at: 1.day.ago)
    assert_raises(RecordErase::Forbidden) { RecordErase.new(record: contact, by: inactive_owner).perform!(confirmation: "DELETE Jordan Ellis") }

    assert Contact.exists?(contact.id)
  end

  test "refuses blank or mismatched confirmation strings with zero data loss" do
    contact = contacts(:jordan)
    [ nil, "", "   ", "Jordan Ellis", "DELETE Jordan", "DELETE Someone Else", "ERASE Jordan Ellis" ].each do |bad|
      err = assert_raises(RecordErase::Invalid) do
        RecordErase.new(record: contact, by: @owner).perform!(confirmation: bad)
      end
      assert_match(/DELETE Jordan Ellis/, err.message)
      assert Contact.exists?(contact.id)
    end
  end

  test "rolls back everything and keeps blobs intact if destroy fails mid-transaction" do
    contact = Contact.create!(first_name: "Rollback", last_name: "Target", email: "rollback@example.com")
    deal = Deal.create!(name: "Rollback Deal", contact: contact, owner: @owner, pipeline: pipelines(:default), stage: stages(:lead))
    activity = contact.activities.create!(kind: "note", body: "Keep me on rollback", user: @owner)
    contact.files.attach(upload("welcome.txt"))
    blob_id = contact.files.attachments.first.blob_id

    eraser = RecordErase.new(record: contact, by: @owner)
    contact.define_singleton_method(:reload) do |*args|
      super(*args)
      self
    end
    contact.define_singleton_method(:destroy!) { raise ActiveRecord::RecordNotDestroyed.new("Simulated failure", self) }

    assert_raises(RecordErase::Invalid) { eraser.perform!(confirmation: "DELETE Rollback Target") }

    assert Contact.exists?(contact.id)
    assert_equal contact.id, deal.reload.contact_id
    assert Activity.exists?(activity.id)
    assert_equal 1, ActiveStorage::Attachment.where(record: contact).count
    assert ActiveStorage::Blob.exists?(blob_id), "blob must not be purged on rollback"
    assert_equal 0, DomainEvent.where(event_type: "contact.erased", subject_id: contact.id).count
    foreign_keys_hold
  end
end
