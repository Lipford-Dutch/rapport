require "test_helper"

# @me and @today in saved-view filters: what they match, and where they are refused.
class ViewsTokensTest < ActiveSupport::TestCase
  Query = Rapport::Views::Query
  Tokens = Rapport::Views::Tokens

  def deals_for(filters, user: users(:owner))
    query = Query.new(record_type: "Deal", base_scope: Deal.all, filters: filters, user: user)
    [ query.relation.pluck(:id).sort, query.notes ]
  end

  test "@me matches the given member's deals, is not inverts it, and with no member matches nothing and says so" do
    mine, notes = deals_for([ { "field" => "owner", "op" => "eq", "value" => "@me" } ])
    assert_equal Deal.where(owner: users(:owner)).pluck(:id).sort, mine
    assert_empty notes

    others, = deals_for([ { "field" => "owner", "op" => "not_eq", "value" => "@me" } ])
    assert_equal Deal.where.not(owner: users(:owner)).pluck(:id).sort, others

    none, notes = deals_for([ { "field" => "owner", "op" => "eq", "value" => "@me" } ], user: nil)
    assert_empty none
    assert_equal [ Tokens::NO_USER_NOTE ], notes
  end

  test "@me defaults to the signed-in member" do
    Current.session = users(:member).sessions.create!
    query = Query.new(record_type: "Deal", base_scope: Deal.all, filters: [ { "field" => "owner", "op" => "eq", "value" => "@me" } ])
    assert_equal Deal.where(owner: users(:member)).pluck(:id).sort, query.relation.pluck(:id).sort
  ensure
    Current.reset
  end

  test "@today on a core date compares with today in the app's zone" do
    travel_to Time.zone.local(2026, 12, 3, 15, 0) do
      deals(:renewal).update_columns(closed_at: Time.zone.local(2026, 12, 3, 9, 0))
      deals(:long_deal).update_columns(closed_at: Time.zone.local(2026, 12, 2, 23, 0))
      Deal.where.not(id: [ deals(:renewal).id, deals(:long_deal).id ]).update_all(closed_at: Time.zone.local(2026, 12, 4, 0, 30))

      today, = deals_for([ { "field" => "closed_at", "op" => "eq", "value" => "@today" } ])
      before, = deals_for([ { "field" => "closed_at", "op" => "lt", "value" => "@today" } ])
      after, = deals_for([ { "field" => "closed_at", "op" => "gt", "value" => "@today" } ])
      assert_equal [ deals(:renewal).id ], today
      assert_equal [ deals(:long_deal).id ], before
      assert_equal Deal.count - 2, after.size
    end
  end

  test "@today on a custom date field" do
    CustomField.create!(record_type: "Deal", key: "follow_up_on", label: "Follow up on", field_type: "date")
    Current.clear_custom_fields_cache
    { renewal: "2026-12-03", long_deal: "2026-12-01" }.each { |name, date| deals(name).update!(custom_fields: { "follow_up_on" => date }) }

    travel_to Time.zone.local(2026, 12, 3, 8, 0) do
      due, = deals_for([ { "field" => "custom.follow_up_on", "op" => "eq", "value" => "@today" } ])
      overdue, = deals_for([ { "field" => "custom.follow_up_on", "op" => "lt", "value" => "@today" } ])
      assert_equal [ deals(:renewal).id ], due
      assert_equal [ deals(:long_deal).id ], overdue
    end
  end

  test "a token where it cannot work is refused by saved views and by the pack validator, and matches nothing" do
    assert_match "owner field", Tokens.error("Deal", "name", "eq", "@me")
    assert_match "is or is not", Tokens.error("Deal", "owner", "contains", "@me")
    assert_match "date fields", Tokens.error("Deal", "name", "eq", "@today")
    assert_match "less than", Tokens.error("Deal", "closed_at", "contains", "@today")
    assert_nil Tokens.error("Deal", "closed_at", "lt", "@today")
    assert_nil Tokens.error("Deal", "name", "eq", "@someone")

    view = SavedView.new(record_type: "Deal", name: "Bad", filters: [ { "field" => "name", "op" => "eq", "value" => "@me" } ])
    assert_not view.valid?
    assert_match "@me works only on the owner field", view.errors.full_messages.to_sentence
    none, = deals_for([ { "field" => "name", "op" => "eq", "value" => "@me" } ])
    assert_empty none

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), "---\nname: tokens\nversion: 1.0.0\ndescription: Tokens\nformat: 1\n")
      File.write(File.join(dir, "fields.yml"), "---\ndeal:\n- key: met_on\n  label: Met on\n  type: date\n- key: note\n  label: Note\n  type: text\n")
      File.write(File.join(dir, "views.yml"), <<~YAML)
        ---
        deal:
        - key: ok
          name: Ok
          filters:
          - field: custom.met_on
            op: lt
            value: "@today"
          - field: owner
            op: eq
            value: "@me"
        - key: bad
          name: Bad
          filters:
          - field: custom.note
            op: eq
            value: "@today"
      YAML
      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert_equal [ "views.yml: deal[1].filters[0].value: @today works only on date fields" ], errors
    end
  end

  test "filter chips read @me and @today as words" do
    assert_equal "Owner is me", Query.filter_phrase("Deal", { "field" => "owner", "op" => "eq", "value" => "@me" })
    assert_equal "Closed is less than today", Query.filter_phrase("Deal", { "field" => "closed_at", "op" => "lt", "value" => "@today" })
  end

  test "lost reason, status and closing date are deal filter, sort and column fields" do
    %w[lost_reason status closed_at].each do |field|
      assert Query.valid_filter_field?("Deal", field), field
      assert Query.valid_sort_field?("Deal", field), field
      assert Query.valid_column?("Deal", field), field
    end
    deals(:renewal).lose!(reason: "Went elsewhere", by: users(:owner))
    found, = deals_for([ { "field" => "lost_reason", "op" => "contains", "value" => "elsewhere" } ])
    assert_equal [ deals(:renewal).id ], found
    sorted = Query.new(record_type: "Deal", base_scope: Deal.all, sort: { "field" => "status", "direction" => "asc" }).relation
    assert_equal Deal.order(:status, :id).pluck(:id), sorted.pluck(:id)
  end
end
