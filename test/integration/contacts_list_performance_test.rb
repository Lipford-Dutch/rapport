require "test_helper"

class ContactsListPerformanceTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "listing 10,000 contacts with five custom fields and tags uses a bounded query count" do
    CustomField.create!(
      record_type: "Contact",
      key: "region_code",
      label: "Region code",
      field_type: "text",
      group_name: "Qualification",
      position: 5
    )

    now = Time.current.utc
    vip_id = tags(:vip).id
    wholesale_id = tags(:wholesale).id

    10.times do |batch|
      rows = Array.new(1000) do |i|
        n = batch * 1000 + i
        {
          first_name: "Bulk#{n}",
          last_name: "Contact#{format('%05d', n)}",
          email: "bulk#{n}@example.com",
          custom_values: {
            "referral_source" => "Import",
            "priority_score" => n % 100,
            "renewal_date" => "2026-06-15",
            "account_tier" => "Standard",
            "region_code" => "R#{n % 10}"
          },
          created_at: now,
          updated_at: now
        }
      end
      Contact.insert_all!(rows)
    end

    bulk_ids = Contact.where("first_name LIKE 'Bulk%'").order(:id).limit(200).pluck(:id)
    tagging_rows = bulk_ids.flat_map do |cid|
      [
        { tag_id: vip_id, taggable_type: "Contact", taggable_id: cid, created_at: now },
        { tag_id: wholesale_id, taggable_type: "Contact", taggable_id: cid, created_at: now }
      ]
    end
    Tagging.insert_all!(tagging_rows)

    assert_operator Contact.active.count, :>=, 10_000

    cols = %w[referral_source priority_score renewal_date account_tier region_code]

    page1_queries = count_queries do
      get contacts_path(cols: cols)
      assert_response :success
    end
    assert_operator page1_queries, :<=, 15, "Expected bounded query count on page 1, got #{page1_queries}"

    sort_queries = count_queries do
      get contacts_path(cols: cols, sort: "custom:priority_score", dir: "desc")
      assert_response :success
    end
    assert_operator sort_queries, :<=, 15, "Expected bounded query count on custom-column sort, got #{sort_queries}"

    custom_fields(:contact_source).update!(required: true)
    error_queries = count_queries do
      post contacts_path, params: {
        contact: {
          first_name: "Invalid",
          custom_fields: {
            referral_source: "",
            priority_score: "not-a-number",
            renewal_date: "not-a-date",
            account_tier: "InvalidTier",
            region_code: "R1"
          }
        }
      }
      assert_response :unprocessable_entity
    end
    assert_operator error_queries, :<=, 10, "Expected bounded query count on validation-error re-render, got #{error_queries}"
  end

  private
    def count_queries(&block)
      count = 0
      callback = lambda do |_name, _started, _finished, _unique_id, payload|
        next if payload[:name] == "SCHEMA" || payload[:cached]
        next if payload[:sql].start_with?("BEGIN", "COMMIT", "ROLLBACK", "SAVEPOINT", "RELEASE")

        count += 1
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
      count
    end
end
