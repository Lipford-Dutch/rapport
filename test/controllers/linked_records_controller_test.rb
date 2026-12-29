require "test_helper"

# The deal's Connected apps panel (Link v1 SPEC §2.1, §7, §11.2, §11.3): the
# lazily loaded delivery badge with its 5-minute cache and offline fallback,
# linking by address, and starting a Cairn project from a won deal.
class LinkedRecordsControllerTest < ActionDispatch::IntegrationTest
  include LinkTestHelper
  include ActiveJob::TestHelper

  PREVIEW = {
    "type" => "project", "id" => "3", "url" => "#{LinkTestHelper::PEER_ORIGIN}/projects/3", "title" => "Website rebuild",
    "status" => "Active", "subtitle" => "Acme Corp", "progress" => { "done" => 12, "total" => 18 }, "updated_at" => "2026-12-19T14:58:00Z"
  }.freeze

  setup do
    sign_in_as users(:member)
    @deal = deals(:renewal)
  end

  def answer_previews(transport, preview = PREVIEW, cache_seconds: 300)
    transport.on(:post, "/api/link/v1/previews") do |request|
      refs = JSON.parse(request.body)["refs"]
      [ 200, { protocol: "link/v1", cache_seconds: cache_seconds, previews: refs.map { |ref| { ref: ref, preview: preview } } } ]
    end
  end

  test "with no connected app the deal page shows no Link panel and names no other app" do
    get deal_path(@deal)
    assert_response :success
    assert_no_match(/Connected apps|cairn/i, response.body.gsub(/<nav class="nav-group" aria-label="Workspace">.*?<\/nav>/m, ""))
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(@deal, :links)}", count: 0
  end

  test "the deal page renders the panel lazily and never calls the other app while rendering" do
    connection = create_cairn_connection!
    link_project!(connection, @deal)
    transport = fake_peer!
    answer_previews(transport)

    get deal_path(@deal)
    assert_response :success
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(@deal, :links)}[loading=lazy][src=?]", deal_links_path(@deal)
    assert_empty transport.requests, "previews load after the page renders"
  end

  test "the delivery badge shows the preview, is cached for 5 minutes and refetched after" do
    connection = create_cairn_connection!
    link_project!(connection, @deal)
    transport = fake_peer!
    answer_previews(transport)

    get deal_links_path(@deal)
    assert_response :success
    assert_includes response.body, "Website rebuild"
    assert_includes response.body, "Active"
    assert_includes response.body, "Acme Corp · 12 of 18 done · as of less than a minute ago"
    assert_select "progress[value='12'][max='18']"
    request = transport.requests.last
    assert_equal 3, request[:timeout], "previews use a 3 s timeout"
    assert_empty Rapport::Link::Contract.errors("previews-request", JSON.parse(request[:body]))

    get deal_links_path(@deal)
    assert_equal 1, transport.requests.size, "a fresh preview is served from the cache"

    travel 301.seconds do
      get deal_links_path(@deal)
      assert_equal 2, transport.requests.size
    end
  end

  test "when the other app is unreachable the cached preview stays with its age; never fetched says unavailable" do
    connection = create_cairn_connection!
    link = link_project!(connection, @deal)
    transport = fake_peer!
    transport.on(:post, "/api/link/v1/previews") { raise Net::ReadTimeout }

    get deal_links_path(@deal)
    assert_response :success
    assert_includes response.body, "preview unavailable right now"
    assert_includes response.body, "Website rebuild", "the link's stored title still shows"

    link.update!(preview: PREVIEW, preview_state: "ok", preview_fetched_at: 2.hours.ago, preview_attempted_at: 2.hours.ago)
    get deal_links_path(@deal)
    assert_includes response.body, "12 of 18 done · as of about 2 hours ago"
    assert_select ".linked-record--stale"
    assert_match(/did not answer/, connection.reload.last_error)

    requests = transport.requests.size
    get deal_links_path(@deal)
    assert_equal requests, transport.requests.size, "a failed fetch is not retried for a minute"
  end

  test "a preview that is gone says so; a paused or revoked connection shows the cache or a plain link" do
    connection = create_cairn_connection!
    link = link_project!(connection, @deal)
    transport = fake_peer!
    answer_previews(transport, nil)

    get deal_links_path(@deal)
    assert_includes response.body, "No longer available"

    link.update!(preview: PREVIEW, preview_state: "ok", preview_fetched_at: 1.hour.ago)
    connection.pause!("owner")
    get deal_links_path(@deal)
    assert_includes response.body, "Connection paused; showing the last preview."
    assert_equal 1, transport.requests.size, "a paused connection calls out for nothing"

    connection.update_columns(status: "revoked", status_reason: "owner", revoked_at: Time.current)
    get deal_links_path(@deal)
    assert_select "a.linked-record__title[href=?]", "#{PEER_ORIGIN}/projects/3"
    assert_not_includes response.body, "12 of 18 done"
  end

  test "a preview whose URL is on another origin is discarded" do
    connection = create_cairn_connection!
    link_project!(connection, @deal)
    transport = fake_peer!
    answer_previews(transport, PREVIEW.merge("url" => "https://evil.example.com/projects/3"))
    get deal_links_path(@deal)
    assert_nil LinkedRecord.last.preview_state
  end

  test "a member links a Cairn project by its address and Rapport tells Cairn" do
    connection = create_cairn_connection!
    transport = fake_peer!
    answer_previews(transport)

    post deal_links_path(@deal), params: { connection_id: connection.id, url: "#{PEER_ORIGIN}/projects/3" }
    assert_redirected_to deal_path(@deal)
    link = LinkedRecord.find_by!(subject: @deal)
    assert_equal %w[project 3 Website\ rebuild], [ link.remote_type, link.remote_id, link.remote_title ]
    assert_equal "link.created", connection.outbox_events.last.event_type

    post deal_links_path(@deal), params: { connection_id: connection.id, url: "https://evil.example.com/projects/3" }
    follow_redirect!
    assert_includes response.body, "is not on https://cairn.example.com"

    delete deal_link_path(@deal, link)
    assert_not LinkedRecord.exists?(link.id)
    assert_equal "link.deleted", connection.outbox_events.last.event_type
  end

  test "companies get the same panel" do
    connection = create_cairn_connection!
    company = companies(:northstar)
    link_project!(connection, company)
    answer_previews(fake_peer!)
    get company_path(company)
    assert_select "turbo-frame[src=?]", company_links_path(company)
    get company_links_path(company)
    assert_includes response.body, "12 of 18 done"
  end

  # -------------------------------------------------------- start project

  test "Start project shows only on a won deal with a Cairn connection that may start projects" do
    connection = create_cairn_connection!
    fake_peer!
    get deal_links_path(@deal)
    assert_no_match(/Start Cairn project/, response.body)

    won = deals(:spring_order)
    get deal_links_path(won)
    assert_includes response.body, "Start Cairn project"

    connection.update!(scopes_granted_by_peer: %w[previews:read events:read events:write])
    get deal_links_path(won)
    assert_no_match(/Start Cairn project/, response.body)
  end

  test "starting a project sends the closed body with the idempotency key and links the deal" do
    connection = create_cairn_connection!
    won = deals(:spring_order)
    transport = fake_peer!
    sent = []
    transport.on(:post, "/api/projects") do |request|
      sent << request
      reply = link_fixture("valid/rapport-cairn-project-create-response/created.json")
      reply["external_ref"] = reply["external_ref"].merge("id" => won.id.to_s, "url" => "#{LOCAL_ORIGIN}/deals/#{won.id}")
      reply["created"] = sent.size == 1
      [ sent.size == 1 ? 201 : 200, reply ]
    end

    get new_deal_cairn_project_path(won, connection_id: connection.id)
    assert_response :success
    assert_includes response.body, "Never its value, notes or contacts"

    2.times do
      post deal_cairn_projects_path(won), params: { connection_id: connection.id, name: "Spring install", template_id: "7",
        member_emails: [ users(:owner).email_address, users(:member).email_address ] }
      assert_redirected_to deal_path(won)
    end

    body = JSON.parse(sent.first.body)
    assert_empty Rapport::Link::Contract.errors("rapport-cairn-project-create-request", body)
    assert_equal Rapport::Link::Links.cairn_project_idempotency_key(won), sent.first["Idempotency-Key"]
    assert_equal sent.first["Idempotency-Key"], sent.second["Idempotency-Key"], "a double click sends the same idempotency key"
    assert_equal "Bearer #{connection.outbound_token}", sent.first["Authorization"]
    assert_equal({ "protocol" => "link/v1", "name" => "Spring install", "template_id" => "7",
                   "member_emails" => [ users(:owner).email_address, users(:member).email_address ],
                   "external_ref" => { "app" => "rapport", "type" => "deal", "id" => won.id.to_s,
                                       "url" => "#{LOCAL_ORIGIN}/deals/#{won.id}", "title" => won.name },
                   "trigger" => "user_action" }, body)
    assert_no_match(/1250|value|notes|phone/, sent.first.body)
    assert_equal 1, LinkedRecord.where(subject: won, remote_type: "project").count, "a replay links the same project once"
  end

  test "reopening and winning a deal again allows starting a second project with a fresh idempotency key" do
    connection = create_cairn_connection!
    won = deals(:spring_order)
    transport = fake_peer!
    sent = []
    transport.on(:post, "/api/projects") do |request|
      sent << request
      id = (sent.size + 10).to_s
      reply = link_fixture("valid/rapport-cairn-project-create-response/created.json")
      reply["project"] = reply["project"].merge("id" => id, "url" => "#{PEER_ORIGIN}/projects/#{id}")
      reply["external_ref"] = reply["external_ref"].merge("id" => won.id.to_s, "url" => "#{LOCAL_ORIGIN}/deals/#{won.id}")
      [ 201, reply ]
    end

    post deal_cairn_projects_path(won), params: { connection_id: connection.id, name: "First win project" }
    assert_redirected_to deal_path(won)

    # Same win: Start project button is hidden while a project for this win is already linked.
    get deal_links_path(won)
    assert_no_match(/Start Cairn project/, response.body)

    # Reopen and win again at a later time.
    travel 5.minutes do
      won.reopen!(by: users(:owner))
      won.win!(by: users(:owner))

      get deal_links_path(won)
      assert_includes response.body, "Start Cairn project"

      post deal_cairn_projects_path(won), params: { connection_id: connection.id, name: "Second win project" }
      assert_redirected_to deal_path(won)
    end

    assert_equal 2, sent.size
    refute_equal sent.first["Idempotency-Key"], sent.second["Idempotency-Key"]
    assert_equal 2, LinkedRecord.where(subject: won, remote_type: "project").count
  end

  test "an open deal, a refusal and an unreachable Cairn never link anything" do
    connection = create_cairn_connection!
    transport = fake_peer!
    post deal_cairn_projects_path(@deal), params: { connection_id: connection.id, name: "Nope" }
    assert_redirected_to deal_path(@deal)
    assert_empty transport.requests

    won = deals(:spring_order)
    transport.on(:post, "/api/projects") { [ 409, { error: { code: "idempotency_conflict", message: "Busy." } } ] }
    post deal_cairn_projects_path(won), params: { connection_id: connection.id, name: "Spring" }
    follow_redirect!
    assert_includes response.body, "already being started"

    transport.on(:post, "/api/projects") { raise Errno::ECONNREFUSED }
    post deal_cairn_projects_path(won), params: { connection_id: connection.id, name: "Spring" }
    follow_redirect!
    assert_includes response.body, "could not be reached"
    assert_equal 0, LinkedRecord.count
  end

  test "winning a deal never starts a project by itself" do
    create_cairn_connection!
    transport = fake_peer!
    perform_enqueued_jobs { @deal.win!(by: users(:owner)) }
    assert_empty transport.requests_to("/api/projects")
  end

  test "a member can approve or decline a pending peer-initiated link" do
    connection = create_cairn_connection!
    pending_link = LinkedRecord.create!(
      link_connection: connection, subject: @deal, remote_app: "cairn",
      remote_type: "project", remote_id: "77", remote_url: "#{PEER_ORIGIN}/projects/77",
      remote_title: "Peer proposed", created_from: "peer", status: "pending"
    )
    transport = fake_peer!
    answer_previews(transport)

    get deal_links_path(@deal)
    assert_response :success
    assert_includes response.body, "Pending approval"
    assert_includes response.body, "Approve"
    assert_includes response.body, "Decline"
    assert_select "form[data-turbo-confirm*='gives Cairn no access to this deal.']"
    assert_empty transport.requests, "pending links do not fetch previews before approval"

    patch approve_deal_link_path(@deal, pending_link)
    assert_redirected_to deal_path(@deal)
    assert pending_link.reload.accepted?
    get deal_links_path(@deal)
    assert_select "form[data-turbo-confirm*='The link is removed from this deal; the record stays in Cairn.']"

    # Previews now answer for the approved link.
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: [ { type: "deal", id: @deal.id.to_s } ] }),
      headers: bearer(connection)
    assert_response :success
    assert_equal @deal.name, JSON.parse(response.body).dig("previews", 0, "preview", "title")

    # Declining a pending link removes it and informs the peer.
    other = LinkedRecord.create!(
      link_connection: connection, subject: companies(:harbor), remote_app: "cairn",
      remote_type: "project", remote_id: "78", remote_url: "#{PEER_ORIGIN}/projects/78",
      remote_title: "Declined project", created_from: "peer", status: "pending"
    )
    delete company_link_path(companies(:harbor), other)
    assert_redirected_to company_path(companies(:harbor))
    assert_equal "Declined link to Declined project.", flash[:notice]
    assert_not LinkedRecord.exists?(other.id)
    assert_equal "link.deleted", connection.outbox_events.last.event_type
  end

  test "after a connection is forgotten, accepted links and waiting requests are plain addresses with nothing to approve" do
    connection = create_cairn_connection!
    %w[accepted pending].each_with_index do |status, i|
      LinkedRecord.create!(link_connection: connection, subject: @deal, remote_app: "cairn", remote_type: "project",
        remote_id: "8#{i}", remote_url: "#{PEER_ORIGIN}/projects/8#{i}", remote_title: "The #{status} one", created_from: "peer", status: status)
    end
    transport = fake_peer!
    sign_in_as users(:owner)
    get connected_apps_path
    assert_select "form[data-turbo-confirm*='Sharing stops, live previews end, and links become plain addresses.']"
    patch forget_connected_app_path(connection)

    get deal_links_path(@deal)
    assert_empty transport.requests, "no preview is fetched"
    assert_select "a.linked-record__title", 2
    assert_select "button", text: "Unlink", count: 2
    assert_select "button", text: /Approve|Decline/, count: 0
    assert_select ".chip", count: 0

    # A page still open from before keeps its Approve button.
    waiting = LinkedRecord.find_by!(remote_title: "The pending one")
    patch polymorphic_path([ :approve, @deal, :link ], id: waiting.id)
    assert_redirected_to deal_path(@deal)
    assert_equal "Cairn is no longer connected.", flash[:alert]
    assert waiting.reload.pending?

    delete deal_link_path(@deal, waiting)
    assert_equal "Unlinked The pending one.", flash[:notice]
  end

  test "merging a company moves its links to the company kept" do
    connection = create_cairn_connection!
    kept, duplicate = companies(:northstar), companies(:harbor)
    link_project!(connection, kept, id: "3")
    link_project!(connection, duplicate, id: "3")
    link_project!(connection, duplicate, id: "4")
    RecordMerge.new(survivor: kept, duplicate: duplicate, by: users(:owner)).perform!
    assert_equal %w[3 4], LinkedRecord.where(subject: kept).order(:remote_id).pluck(:remote_id)
    assert_equal 0, LinkedRecord.where(subject_type: "Company", subject_id: duplicate.id).count
  end
end
