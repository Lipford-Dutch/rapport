require "test_helper"

# B33: every template both shipped packs install fills in on the pack's own
# sample data. No "{{" reaches the customer, and every variable a template
# uses is one the renderer knows; what is left is a [fill-in] or a field the
# sample leaves blank.
class PackTemplatesRenderTest < ActiveSupport::TestCase
  PACKS = { "general" => Rails.root.join("packs/general"), "auto-dealer" => Rails.root.join("packs/auto-dealer") }.freeze

  setup do
    [ DealStageChange, Activity, Task, Deal, Contact, Company, Stage, Pipeline, CustomField, SavedView,
      MessageTemplate, ScheduleRun, TaskSchedule, InstalledPack ].each(&:delete_all)
    Current.clear_custom_fields_cache
    PACKS.each_value do |dir|
      result = Rapport::Packs::Installer.install(dir, sample: true, owner: users(:owner))
      assert result.success?, result.errors.join("\n")
    end
    Rapport::Templates::Business.update(name: "Northside", phone: "555-0100")
  end

  test "every template of both packs renders on every sample deal and contact without braces" do
    PACKS.each_key do |pack_name|
      templates = MessageTemplate.where(pack_name: pack_name).to_a
      assert templates.any?, "#{pack_name} installed no templates"
      deals = Deal.joins(:pipeline).where(pipelines: { pack_name: pack_name }).to_a
      assert deals.any?, "#{pack_name} has no sample deals"
      subjects = deals + deals.filter_map(&:contact).uniq

      templates.each do |template|
        subjects.each do |subject|
          rendered = template.render_for(subject, user: users(:owner))
          where = "#{pack_name}/#{template.key} on #{subject.class.name} #{subject.id}"
          refute_includes rendered.body, "{{", where
          refute_includes rendered.subject.to_s, "{{", where
          assert_empty rendered.unfilled.select { |u| u[:reason] == "unknown" }, where
        end
      end
    end
  end

  test "an auto-dealer text fills in the vehicle, the member and the business" do
    deal = Deal.find_by!(external_id: "ad-d-01")
    rendered = MessageTemplate.find_by!(key: "first-response-text").render_for(deal, user: users(:owner))
    assert_equal "Hi #{deal.contact.first_name}, this is Alex at Northside. Got your question about the 2027 Halden Sable, " \
      "and it is still here. Is a call or text easier for you? Reply STOP to opt out.", rendered.body
    assert_empty rendered.unfilled

    rendered = MessageTemplate.find_by!(key: "unsold-day-1").render_for(deal, user: users(:owner))
    assert_includes rendered.body, "- 2027 Halden Sable, stock LM-N1000"
    assert_includes rendered.body, "Alex Rivera\nNorthside · 555-0100"
    assert_equal [ { variable: "what matters most to them", reason: "fill_in" } ], rendered.unfilled
  end
end
