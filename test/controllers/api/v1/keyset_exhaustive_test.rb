require "test_helper"

module Api
  module V1
    class KeysetExhaustiveTest < ActionDispatch::IntegrationTest
      CUSTOM_TYPES = [
        { key: "cf_text", label: "CF Text", field_type: "text", options: [] },
        { key: "cf_num", label: "CF Num", field_type: "number", options: [] },
        { key: "cf_date", label: "CF Date", field_type: "date", options: [] },
        { key: "cf_select", label: "CF Select", field_type: "select", options: %w[Alpha beta Gamma] },
        { key: "cf_check", label: "CF Check", field_type: "checkbox", options: [] }
      ].freeze

      setup do
        @user = users(:owner)
        @other_user = users(:member)
        @token = ApiToken.generate_for!(user: @user, name: "Exhaustive Keyset Token", access_level: "read_only")
        @headers = { "Authorization" => "Bearer #{@token.plaintext_token}" }
        seed_records!
      end

      test "every record type default order pages identically to full list" do
        %w[contacts companies deals tasks activities].each do |endpoint|
          assert_paginates_identically("/api/v1/#{endpoint}", {}, "default #{endpoint}")
        end
      end

      test "company timeline with occurred_at ties pages identically to full list" do
        company = @companies.first
        assert_paginates_identically("/api/v1/companies/#{company.id}/timeline", {}, "company timeline")
      end

      test "every Contact sort column and custom field type pages identically in asc and desc" do
        fields = Contact::SORT_COLUMNS + CUSTOM_TYPES.map { |c| "custom.#{c[:key]}" }
        fields.each do |field|
          %w[asc desc].each do |dir|
            view = create_sort_view("Contact", field, dir)
            assert_paginates_identically("/api/v1/contacts", { view: view.key }, "Contact #{field} #{dir}")
          end
        end
      end

      test "every Company sort column and custom field type pages identically in asc and desc" do
        fields = Company::SORT_COLUMNS + CUSTOM_TYPES.map { |c| "custom.#{c[:key]}" }
        fields.each do |field|
          %w[asc desc].each do |dir|
            view = create_sort_view("Company", field, dir)
            assert_paginates_identically("/api/v1/companies", { view: view.key }, "Company #{field} #{dir}")
          end
        end
      end

      test "every Deal sort column and custom field type pages identically in asc and desc" do
        fields = Deal::SORT_COLUMNS + CUSTOM_TYPES.map { |c| "custom.#{c[:key]}" }
        fields.each do |field|
          %w[asc desc].each do |dir|
            view = create_sort_view("Deal", field, dir)
            assert_paginates_identically("/api/v1/deals", { view: view.key }, "Deal #{field} #{dir}")
          end
        end
      end

      private
        def create_sort_view(record_type, field, dir)
          key = "ks_#{record_type.downcase}_#{field.gsub(/[^a-z0-9]+/, '_')}_#{dir}"
          SavedView.create!(
            record_type: record_type,
            key: key,
            name: "#{record_type} #{field} #{dir}",
            sort: { "field" => field, "direction" => dir },
            shared: true,
            created_by: @user
          )
        end

        def assert_paginates_identically(path, query, label)
          get path, params: query.merge(limit: 200), headers: @headers
          assert_response :success, "Full fetch failed for #{label}: #{response.body}"
          expected_ids = response.parsed_body["data"].map { |r| r["id"] }
          assert_operator expected_ids.size, :>=, 5, "Expected at least 5 rows for #{label}"

          collected = []
          cursor = nil
          pages = 0
          loop do
            pages += 1
            assert_operator pages, :<=, expected_ids.size + 2, "Pagination loop did not terminate for #{label}"
            params = query.merge(limit: 2)
            params[:cursor] = cursor if cursor
            get path, params: params, headers: @headers
            assert_response :success, "Page #{pages} failed for #{label}: #{response.body}"
            body = response.parsed_body
            page_ids = body["data"].map { |r| r["id"] }
            collected.concat(page_ids)
            cursor = body.dig("pagination", "next_cursor")
            break unless body.dig("pagination", "has_more")
            assert cursor.present?, "Expected next_cursor when has_more is true for #{label}"
          end

          assert_equal collected.uniq, collected, "Duplicate ids returned while paging #{label}: #{collected.inspect}"
          assert_equal expected_ids, collected, "Paged ids mismatch for #{label}"
        end

        def seed_records!
          %w[Contact Company Deal].each do |rt|
            CUSTOM_TYPES.each_with_index do |cf, idx|
              CustomField.find_or_create_by!(record_type: rt, key: cf[:key]) do |f|
                f.label = cf[:label]
                f.field_type = cf[:field_type]
                f.options = cf[:options]
                f.position = 100 + idx
              end
            end
          end

          base_time = Time.utc(2026, 6, 15, 12, 0, 0)
          custom_samples = [
            { "cf_text" => "Alpha", "cf_num" => 10, "cf_date" => "2026-05-01", "cf_select" => "Alpha", "cf_check" => "true" },
            { "cf_text" => "alpha", "cf_num" => 10, "cf_date" => "2026-05-01", "cf_select" => "beta", "cf_check" => "false" },
            { "cf_text" => "Beta", "cf_num" => 25.5, "cf_date" => "2026-06-15", "cf_select" => "Alpha", "cf_check" => "true" },
            {},
            { "cf_text" => "beta", "cf_num" => 5, "cf_date" => "2026-04-01", "cf_select" => "Gamma", "cf_check" => "false" },
            {}
          ]

          # Owner sorts walk ties, two members and records with no owner.
          owners = [ @user, nil, @other_user, @user, nil, @other_user ]

          @companies = [
            { name: "Alpha Co", website: "https://alpha.example.com", phone: "555-0100", last_activity_at: base_time },
            { name: "alpha co", website: nil, phone: "555-0100", last_activity_at: base_time },
            { name: "Beta Co", website: "https://beta.example.com", phone: nil, last_activity_at: base_time - 1.hour },
            { name: "beta co", website: "https://beta.example.com", phone: "555-0200", last_activity_at: nil },
            { name: "Gamma Co", website: nil, phone: nil, last_activity_at: base_time + 1.hour },
            { name: "Delta Co", website: "https://delta.example.com", phone: "555-0300", last_activity_at: nil }
          ].each_with_index.map do |attrs, i|
            c = Company.create!(attrs.except(:last_activity_at).merge(custom_fields: custom_samples[i], owner: owners[i]))
            c.update_columns(
              created_at: base_time + (i / 2).minutes,
              updated_at: base_time + ((i + 1) / 2).minutes,
              last_activity_at: attrs[:last_activity_at]
            )
            c
          end

          @contacts = [
            { first_name: "Alice", last_name: "Smith", email: "a@example.com", phone: "555-1000", title: "CEO", company: @companies[0], last_activity_at: base_time },
            { first_name: "alice", last_name: "Smith", email: "a@example.com", phone: nil, title: "ceo", company: @companies[1], last_activity_at: base_time },
            { first_name: "Bob", last_name: "smith", email: nil, phone: "555-1000", title: nil, company: nil, last_activity_at: nil },
            { first_name: "Cara", last_name: nil, email: "cara@example.com", phone: "555-2000", title: "VP", company: @companies[2], last_activity_at: base_time - 2.hours },
            { first_name: "Dan", last_name: nil, email: nil, phone: nil, title: "VP", company: nil, last_activity_at: nil },
            { first_name: "Eve", last_name: "Adams", email: "eve@example.com", phone: "555-3000", title: "CTO", company: @companies[0], last_activity_at: base_time + 2.hours }
          ].each_with_index.map do |attrs, i|
            c = Contact.create!(attrs.except(:last_activity_at).merge(custom_fields: custom_samples[i], owner: owners.rotate(1)[i]))
            c.update_columns(
              created_at: base_time + (i / 2).minutes,
              updated_at: base_time + ((i + 1) / 2).minutes,
              last_activity_at: attrs[:last_activity_at]
            )
            c
          end

          pipeline = pipelines(:default)
          stages = pipeline.stages.order(:position).to_a
          s1 = stages[0]
          s2 = stages[1] || s1

          @deals = [
            { name: "Alpha Deal", contact: @contacts[0], company: @companies[0], value: 1000, owner: @user, stage: s1, expected_close_on: Date.new(2026, 7, 1), status: "open", closed_at: nil, lost_reason: nil, last_activity_at: base_time },
            { name: "alpha deal", contact: @contacts[1], company: @companies[1], value: 1000, owner: @other_user, stage: s1, expected_close_on: Date.new(2026, 7, 1), status: "won", closed_at: base_time, lost_reason: nil, last_activity_at: base_time },
            { name: "Beta Deal", contact: @contacts[2], company: nil, value: 500.50, owner: @user, stage: s2, expected_close_on: nil, status: "lost", closed_at: base_time, lost_reason: "Budget", last_activity_at: nil },
            { name: "beta deal", contact: @contacts[3], company: @companies[2], value: 2500, owner: @other_user, stage: s2, expected_close_on: Date.new(2026, 6, 1), status: "lost", closed_at: base_time - 1.day, lost_reason: "budget", last_activity_at: base_time - 1.hour },
            { name: "Gamma Deal", contact: @contacts[4], company: nil, value: 0, owner: @user, stage: s1, expected_close_on: nil, status: "open", closed_at: nil, lost_reason: nil, last_activity_at: nil },
            { name: "Delta Deal", contact: @contacts[5], company: @companies[0], value: 500.50, owner: @user, stage: s2, expected_close_on: Date.new(2026, 8, 1), status: "won", closed_at: base_time + 1.day, lost_reason: nil, last_activity_at: base_time + 1.hour }
          ].each_with_index.map do |attrs, i|
            d = Deal.create!(
              name: attrs[:name], contact: attrs[:contact], company: attrs[:company],
              value: attrs[:value], owner: attrs[:owner], pipeline: pipeline, stage: attrs[:stage],
              expected_close_on: attrs[:expected_close_on], custom_fields: custom_samples[i]
            )
            d.update_columns(
              contact_id: i == 4 ? nil : d.contact_id,
              status: attrs[:status],
              closed_at: attrs[:closed_at],
              lost_reason: attrs[:lost_reason],
              created_at: base_time + (i / 2).minutes,
              updated_at: base_time + ((i + 1) / 2).minutes,
              last_activity_at: attrs[:last_activity_at]
            )
            d
          end

          6.times do |i|
            Task.create!(title: "Task #{i}", due_on: Date.new(2026, 6, 1) + (i / 2).days, owner: @user, subject: @deals[i])
          end

          # Company timeline with ties on occurred_at across company, contact, and deal.
          6.times do |i|
            subject = [ @companies[0], @contacts[0], @deals[0] ][i % 3]
            subject.activities.create!(kind: "note", body: "Note #{i}", user: @user, occurred_at: base_time - (i / 2).minutes)
          end
        end
    end
  end
end
