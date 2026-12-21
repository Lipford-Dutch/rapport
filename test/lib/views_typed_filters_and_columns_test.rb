require "test_helper"

class ViewsTypedFiltersAndColumnsTest < ActiveSupport::TestCase
  test "every field type refuses a wrong value and accepts a valid one" do
    CustomField.create!(record_type: "Deal", key: "score", label: "Score", field_type: "number")
    CustomField.create!(record_type: "Deal", key: "budget", label: "Budget", field_type: "currency")
    CustomField.create!(record_type: "Deal", key: "kickoff_on", label: "Kickoff", field_type: "date")
    CustomField.create!(record_type: "Deal", key: "verified", label: "Verified", field_type: "checkbox")
    CustomField.create!(record_type: "Deal", key: "channels", label: "Channels", field_type: "multi_select", options: %w[Email Phone])
    Current.clear_custom_fields_cache

    refused = [
      [ "Deal", "value", "gt", "abc", /not a number/ ],
      [ "Deal", "custom.score", "eq", "lots", /not a number/ ],
      [ "Deal", "custom.budget", "lt", "free", /not a number/ ],
      [ "Deal", "expected_close_on", "lt", "soon", /not a date/ ],
      [ "Deal", "expected_close_on", "eq", "2026-13-40", /not a date/ ],
      [ "Deal", "expected_close_on", "not_eq", "@today", /@today works only/ ],
      [ "Deal", "expected_close_on", "eq", "@today-x", /not a date token/ ],
      [ "Deal", "custom.kickoff_on", "gt", "tomorrow", /not a date/ ],
      [ "Deal", "created_at", "lt", "yesterday", /not a date/ ],
      [ "Deal", "custom.verified", "eq", "maybe", /must be yes or no/ ],
      [ "Deal", "status", "eq", "pending", /must be open, won or lost/ ],
      [ "Deal", "stage", "eq", "nonexistent", /not a stage/ ],
      [ "Deal", "pipeline", "eq", "no_such_pipe", /not a pipeline/ ],
      [ "Deal", "owner", "eq", "Ghost Person", /not a member/ ],
      [ "Deal", "custom.deal_priority", "eq", "Platinum", /not one of the options/ ],
      [ "Deal", "custom.channels", "eq", "Fax", /not one of the options/ ],
      [ "Contact", "first_name", "eq", "@me", /@me works only on the owner field/ ],
      [ "Contact", "first_name", "eq", "", /enter a value/ ]
    ]

    refused.each do |record_type, field, op, value, pattern|
      err = Rapport::Views::FilterValues.validate(record_type, field, op, value)
      assert_match pattern, err.to_s, "Expected #{record_type}.#{field} #{op} #{value.inspect} to be refused"

      view = SavedView.new(shared: true, record_type: record_type, name: "Bad #{field}",
        filters: [ { "field" => field, "op" => op, "value" => value } ])
      assert_not view.valid?, "Expected SavedView to refuse #{record_type}.#{field} #{op} #{value.inspect}"
    end

    accepted = [
      [ "Deal", "value", "gt", "4000" ],
      [ "Deal", "custom.score", "eq", "-5.5" ],
      [ "Deal", "custom.budget", "lt", "$1,200.50" ],
      [ "Deal", "expected_close_on", "lt", "2027-01-05" ],
      [ "Deal", "expected_close_on", "lt", "@today-7" ],
      [ "Deal", "custom.kickoff_on", "gt", "@today+7" ],
      [ "Deal", "created_at", "gt", "2026-01-15 09:30" ],
      [ "Deal", "custom.verified", "eq", "true" ],
      [ "Deal", "custom.verified", "eq", "no" ],
      [ "Deal", "status", "eq", "open" ],
      [ "Deal", "stage", "eq", stages(:proposal).key ],
      [ "Deal", "pipeline", "eq", pipelines(:default).key ],
      [ "Deal", "owner", "eq", "@me" ],
      [ "Deal", "owner", "eq", users(:owner).name ],
      [ "Deal", "custom.deal_priority", "eq", "High" ],
      [ "Deal", "custom.channels", "eq", "Email" ],
      [ "Contact", "first_name", "contains", "Jor" ],
      [ "Contact", "phone", "is_empty", "" ]
    ]

    accepted.each do |record_type, field, op, value|
      err = Rapport::Views::FilterValues.validate(record_type, field, op, value)
      assert_nil err, "Expected #{record_type}.#{field} #{op} #{value.inspect} to be accepted, got: #{err}"
    end
  end

  test "field types offer fitting conditions and omit contains on dates and numbers" do
    date_ops = Rapport::Views::FieldTypes.ops_for(:date)
    assert_not_includes date_ops.map(&:last), "contains"
    assert_includes date_ops, [ "is before", "lt" ]
    assert_includes date_ops, [ "is after", "gt" ]

    number_ops = Rapport::Views::FieldTypes.ops_for(:number)
    assert_not_includes number_ops.map(&:last), "contains"
    assert_includes number_ops, [ "is greater than", "gt" ]

    assert_equal :member, Rapport::Views::FieldTypes.kind_for("Deal", "owner")
    member_opts = Rapport::Views::FieldTypes.options_for("Deal", "owner")
    assert_equal [ "Me", "@me" ], member_opts.first
  end

  test "filter chips read naturally for every type" do
    CustomField.create!(record_type: "Deal", key: "verified", label: "Verified", field_type: "checkbox")
    Current.clear_custom_fields_cache

    assert_equal "Expected close is before Jan 5, 2027",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "expected_close_on", "op" => "lt", "value" => "2027-01-05" })
    assert_equal "Expected close is after Jan 5, 2027",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "expected_close_on", "op" => "gt", "value" => "2027-01-05" })
    assert_equal "Owner is me",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "owner", "op" => "eq", "value" => "@me" })
    assert_equal "Stage is #{stages(:proposal).name}",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "stage", "op" => "eq", "value" => stages(:proposal).key })
    assert_equal "Pipeline is #{pipelines(:default).name}",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "pipeline", "op" => "eq", "value" => pipelines(:default).key })
    assert_equal "Verified is Yes",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "custom.verified", "op" => "eq", "value" => "true" })
    assert_equal "Verified is No",
      Rapport::Views::Query.filter_phrase("Deal", { "field" => "custom.verified", "op" => "eq", "value" => "false" })
  end

  test "columns resolution keeps Name first, supports built-in and custom columns, and preserves legacy custom-only URLs" do
    assert_equal %w[name company title email phone tags], Rapport::Views::Columns.default_for("Contact")
    assert_equal %w[name website phone owner tags], Rapport::Views::Columns.default_for("Company")
    assert_equal %w[name contact stage value owner expected_close_on tags], Rapport::Views::Columns.default_for("Deal", view: "open")
    assert_equal %w[name contact stage value owner tags closed_at], Rapport::Views::Columns.default_for("Deal", view: "won")

    explicit = Rapport::Views::Columns.resolve("Contact", params_cols: %w[email custom.account_tier], has_cols_param: true)
    assert_equal %w[name email custom.account_tier], explicit

    legacy = Rapport::Views::Columns.resolve("Contact", params_cols: %w[account_tier], has_cols_param: true)
    assert_equal %w[name company title email phone tags custom.account_tier], legacy

    choices = Rapport::Views::Columns.ordered_choices("Contact", %w[name email custom.account_tier])
    assert_equal %w[name email custom.account_tier], choices.first(3).map(&:key)
    assert choices.first.locked
    assert choices.first.checked
  end

  test "every pack view in general and auto-dealer validates and runs cleanly" do
    Rapport::Packs::Installer.install(Rails.root.join("packs/general"), sample: true, owner: users(:owner))
    Rapport::Packs::Installer.install(Rails.root.join("packs/auto-dealer"), sample: true, owner: users(:owner))

    pack_views = SavedView.where.not(pack_name: nil).to_a
    assert_operator pack_views.size, :>=, 15

    pack_views.each do |view|
      assert view.valid?, "Pack view #{view.pack_name}/#{view.key} invalid: #{view.errors.full_messages.join(', ')}"
      query = Rapport::Views::Query.from_view(view, user: users(:owner))
      query.relation.to_a
      assert_empty query.notes, "Pack view #{view.pack_name}/#{view.key} produced notes: #{query.notes}"

      resource = view.record_type.downcase.pluralize
      result = Rapport::Records.list_result(resource, view: view.key, actor: users(:owner).email_address)
      assert_empty result.notes, "Records.list_result for #{view.pack_name}/#{view.key} produced notes: #{result.notes}"
    end
  end
end
