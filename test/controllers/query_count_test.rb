require "test_helper"

# The deal list, the board and a timeline run a fixed number of queries
# however many rows they show.
class QueryCountTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
  end

  def queries_for(path)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    # A query cached from the previous request would hide one this page runs.
    ActiveRecord::Base.connection.clear_query_cache
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      get path
    end
    assert_response :success
    count
  end

  def add_deals(count)
    stages = pipelines(:default).stages.to_a
    count.times do |i|
      contact = Contact.create!(first_name: "Buyer#{i}", company: companies(:northstar))
      deal = Deal.create!(name: "Deal #{i}", contact: contact, owner: users(:member), stage: stages[i % stages.size], value: 100 + i)
      deal.activities.create!(kind: "note", body: "Entry #{i}", user: users(:member))
      contacts(:jordan).activities.create!(kind: "call", body: "Call #{i}", user: users(:owner), agent_name: "Agent")
      Task.create!(title: "Task #{i}", due_on: Date.current, owner: users(:member), subject: deal)
    end
  end

  test "deal list, board, timelines and task list do not query per row" do
    paths = [ deals_path, deal_board_path, contact_path(contacts(:jordan)), company_path(companies(:northstar)), tasks_path, needs_attention_path ]
    add_deals(5)
    few = paths.map { |path| queries_for(path) }
    add_deals(45)
    many = paths.map { |path| queries_for(path) }

    paths.each_with_index do |path, i|
      assert_operator many[i], :<=, few[i], "#{path} ran #{few[i]} queries with 5 deals and #{many[i]} with 50"
      # The company page also lists its contacts and preloads each kind of
      # record its rolled-up timeline draws from.
      cap = path.start_with?("/companies/") ? 35 : 30
      assert_operator many[i], :<, cap, "#{path} ran #{many[i]} queries"
    end
    assert_operator Deal.active.open.count, :>=, 50
  end
end
