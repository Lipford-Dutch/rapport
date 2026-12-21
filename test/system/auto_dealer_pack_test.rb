require "application_system_test_case"

# The shipped auto-dealer pack in the browser: installed with its sample as
# the main pipeline beside the fixtures' pipelines, and picked at first run.
class AutoDealerPackSystemTest < ApplicationSystemTestCase
  STAGE_NAMES = [ "Lead received", "Contact attempted", "Conversation", "Appointment set", "Appointment shown",
                  "Demo drive", "Write-up", "Negotiation", "Finance office", "Pending delivery" ].freeze

  def install_and_sign_in
    result = Rapport::Packs::Installer.install(Rails.root.join("packs/auto-dealer"), sample: true, owner: users(:owner), primary: true)
    assert result.success?, result.errors.join("\n")

    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "the deal page shows the stage bar and grouped fields for the ten-stage pipeline" do
    install_and_sign_in
    deal = Deal.open.joins(:stage).where(stages: { key: "write_up" }).where("deals.external_id LIKE 'ad-%'").first
    visit deal_path(deal)

    assert_selector ".stage-bar .meta", text: "Stage 7 of 10 · Write-up"
    assert_selector ".stage-track__step", count: 10
    assert_selector ".stage-track__step.is-passed", count: 6
    assert_button "Advance to Negotiation"
    assert_text "Vehicle of interest"
    assert_text "Trade-in"
    assert_text deal.custom_values["stock_number"]

    click_button "Advance to Negotiation"
    assert_selector ".stage-bar .meta", text: "Stage 8 of 10 · Negotiation"
  end

  test "the pack card states the pack's provenance" do
    install_and_sign_in
    visit packs_path
    within(find("article.pack", text: "auto-dealer", match: :first)) do
      assert_selector ".pack__note", text: "not from a dealership"
    end
  end

  test "the board shows exactly the ten stages, other pipelines are a select away, and it works at phone width" do
    install_and_sign_in
    visit deal_board_path
    assert_equal STAGE_NAMES, all(".board-column__head h2").map(&:text)
    select "Sales pipeline", from: "Pipeline"
    assert_selector ".board-column", count: 4
    select "Road to the sale", from: "Pipeline"
    assert_selector ".board-column", count: 10

    page.driver.browser.manage.window.resize_to(390, 844)
    assert_selector "#pipeline-picker", visible: true
    finance = Stage.find_by!(key: "finance_office")
    select "Finance office (#{Deal.open.where(stage: finance).count})", from: "Stage"
    assert_selector "#column_stage_#{finance.id} .deal", minimum: 1
    assert_no_selector "#column_stage_#{Stage.find_by!(key: 'lead_received').id}", visible: true
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"),
           "the page scrolls sideways at phone width"

    select "Sales pipeline", from: "Pipeline"
    assert_selector ".board-column", count: 4, visible: :all
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  test "the manager's lost view lists lost deals with their reasons" do
    install_and_sign_in
    visit deals_path
    open_saved_view "Lost, with reasons"
    assert_selector "td[data-label='Lost reason']", text: "Bought elsewhere"
    assert_selector "a.table__name", count: Pipeline.current.deals.lost.count
  end

  test "archiving a pipeline with open deals is refused; an unused one is archived and leaves the tabs" do
    install_and_sign_in
    visit pipelines_path
    within("#pipeline_2") { click_button "Archive" }
    assert_text "Long pipeline still has 1 open deal"

    deals(:long_deal).win!(by: users(:owner))
    within("#pipeline_2") { click_button "Archive" }
    assert_text "Archived Long pipeline."
    visit deal_board_path
    assert_selector "#pipeline-picker"
    assert_no_selector "#pipeline-picker option", text: "Long pipeline"
  end

  test "picking the pack at first run shows only its pipeline" do
    delete_all_users
    Deal.delete_all
    pipelines(:long).destroy!

    visit root_path
    fill_in "Name", with: "Store Owner"
    fill_in "Email address", with: "owner@store.example"
    fill_in "Password", with: "password123"
    fill_in "Confirm password", with: "password123"
    choose "pack_name_auto-dealer"
    check "Include sample data"
    click_button "Create owner account"
    # One request installs the pack and its sample store (some 6,000 queries):
    # over four seconds on a quiet machine, past the usual ten on a busy one.
    assert_selector "h1", text: "Today", wait: 30

    visit deal_board_path
    assert_no_selector ".pipeline-switch"
    assert_equal STAGE_NAMES, all(".board-column__head h2").map(&:text)
  end
end
