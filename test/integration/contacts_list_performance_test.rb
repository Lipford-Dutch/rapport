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
    # 15, plus the photo preload: one query for attachments, one for blobs when there are any.
    assert_operator page1_queries, :<=, 17, "Expected bounded query count on page 1, got #{page1_queries}"

    sort_queries = count_queries do
      get contacts_path(cols: cols, sort: "custom:priority_score", dir: "desc")
      assert_response :success
    end
    assert_operator sort_queries, :<=, 17, "Expected bounded query count on custom-column sort, got #{sort_queries}"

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
    assert_operator error_queries, :<=, 15, "Expected bounded query count on validation-error re-render, got #{error_queries}"
  end

  test "listing deals with custom columns and tags and loading the deal board use bounded query counts" do
    now = Time.current.utc
    contact_id = contacts(:jordan).id
    company_id = companies(:northstar).id
    owner_id = users(:owner).id
    pipeline_id = pipelines(:default).id
    stage_ids = [ stages(:lead).id, stages(:qualified).id, stages(:proposal).id, stages(:negotiation).id ]
    vip_id = tags(:vip).id

    rows = Array.new(200) do |i|
      {
        name: "Bulk Deal #{i}",
        contact_id: contact_id,
        company_id: company_id,
        value: 1000 + i,
        owner_id: owner_id,
        pipeline_id: pipeline_id,
        stage_id: stage_ids[i % stage_ids.size],
        status: "open",
        custom_values: { "deal_priority" => (i.even? ? "High" : "Standard") },
        created_at: now,
        updated_at: now
      }
    end
    Deal.insert_all!(rows)

    bulk_deal_ids = Deal.where("name LIKE 'Bulk Deal %'").order(:id).limit(100).pluck(:id)
    Tagging.insert_all!(
      bulk_deal_ids.map { |did| { tag_id: vip_id, taggable_type: "Deal", taggable_id: did, created_at: now } }
    )

    list_queries = count_queries do
      get deals_path(cols: [ "deal_priority" ])
      assert_response :success
    end
    # 25: the fixed queries plus one for the pipeline tabs, two for the
    # bulk bar's owners and stages, and one for the workspace currency (the
    # query cache answers it for every row after); none per row.
    assert_operator list_queries, :<=, 25, "Expected bounded query count on deals list, got #{list_queries}"

    sort_queries = count_queries do
      get deals_path(cols: [ "deal_priority" ], sort: "custom:deal_priority", dir: "desc")
      assert_response :success
    end
    assert_operator sort_queries, :<=, 20, "Expected bounded query count on deals custom-column sort, got #{sort_queries}"

    board_queries = count_queries do
      get deal_board_path
      assert_response :success
    end
    assert_operator board_queries, :<=, 20, "Expected bounded query count on deal board, got #{board_queries}"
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
