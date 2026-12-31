require "test_helper"

# Once a person is signed out, nothing of their pages is shown or comes back
# (app/javascript/signed_in.js; in the browser: test/system/signed_out_pages_test.rb).
class SignedInPagesTest < ActionDispatch::IntegrationTest
  test "a page answers for its person and stays out of the browser's store" do
    sign_in_as users(:owner)
    [ contact_path(201), edit_contact_path(201), "/contacts/999999", contact_path(201, format: :html) ].each do |path|
      get path
      assert_equal "no-store", response.headers["Cache-Control"], path
      assert_equal users(:owner).id.to_s, response.headers["X-Signed-In-As"], path
    end
    get contact_path(201)
    assert_select "meta[name=signed-in-as][content='#{users(:owner).id}'][data-check='#{check_session_path}']"
  end

  test "a page refused to a member stays out of the store as well" do
    sign_in_as users(:member)
    get users_path
    assert_response :forbidden
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "signing in for a page only owners may use shows the page that says so" do
    get users_path
    assert_redirected_to new_session_path
    as_turbo = { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }
    post session_path, params: { email_address: users(:member).email_address, password: "password123" }, headers: as_turbo
    assert_redirected_to users_path
    get users_path, headers: as_turbo
    assert_response :forbidden
    assert_equal "text/html", response.media_type
    assert_select ".sidebar__member", /#{users(:member).name}/
  end

  test "public pages, pictures and the app's own files are kept as before" do
    get new_session_path
    assert_equal "nobody", response.headers["X-Signed-In-As"]
    assert_no_match "no-store", response.headers["Cache-Control"]
    assert_select "meta[name=signed-in-as]", 0

    get ActionController::Base.helpers.asset_path("application.js")
    assert_response :success
    assert_no_match "no-store", response.headers["Cache-Control"].to_s

    sign_in_as users(:owner)
    contacts(:jordan).picture.attach(io: file_fixture("logo.png").open, filename: "logo.png", content_type: "image/png")
    get contact_avatar_path(contacts(:jordan))
    assert_match "max-age=31", response.headers["Cache-Control"]
  end

  test "the check says yes to the person who is signed in and no to all else" do
    assert_equal "no", check(users(:owner).id)
    sign_in_as users(:owner)
    assert_equal "yes", check(users(:owner).id)
    # Another member and an id nobody has: the same answer.
    [ users(:member).id, 999_999, "", nil, "#{users(:owner).id} ", [ users(:owner).id ] ].each { |id| assert_equal "no", check(id), id.inspect }
  end

  test "the check says no once the session is over" do
    owner, member = users(:owner), users(:member)
    sign_in_as owner
    delete session_path
    assert_equal "no", check(owner.id)

    sign_in_as owner
    travel(Session::LIFETIME + 1.minute) { assert_equal "no", check(owner.id) }

    sign_in_as member
    member.update_columns(deactivated_at: Time.current)
    assert_equal "no", check(member.id)
  end

  test "the check does not keep a session alive" do
    sign_in_as users(:owner)
    session = Session.last
    travel Session::REFRESH_EVERY + 1.minute do
      assert_no_changes -> { session.reload.updated_at } do
        assert_equal "yes", check(users(:owner).id)
        assert_nil response.headers["Set-Cookie"]
      end
      assert_changes(-> { session.reload.updated_at }) { get contact_path(201) }
    end
  end

  # What the browser puts back would be saved over what somebody else has saved.
  test "no form lets the browser put back what it held" do
    sign_in_as users(:owner)
    pages = %w[/today /tasks /tasks/new /contacts /contacts/new /contacts/201 /contacts/201/edit /companies /companies/new
      /companies/101 /companies/101/edit /deals /deals/new /deals/301 /deals/301/edit /deals/board /packs /search /saved_views/new?record_type=contacts
      /settings/connected_apps /contacts/duplicates /companies/duplicates /pipelines /settings/general
      /custom_fields /users /import/new /templates/new /schedules/new /webhooks /inbound_webhooks /settings/api /reports /account]
    fields = 0
    pages.each do |path|
      get path
      follow_redirect! if response.redirect?
      assert_response :success, path
      css_select("input:not([type=hidden]):not([type=submit]):not([type=password]):not([type=file]), select, textarea").each do |field|
        form = field["form"] ? css_select("##{field["form"]}").first : field.ancestors("form").first
        next if form.nil? || form["method"] == "dialog" # sent nowhere
        own = field["autocomplete"] if field.name == "input" && !%w[checkbox radio].include?(field["type"])
        assert_equal "off", own || form["autocomplete"], "#{path}: #{field.to_s.squish.first(160)}"
        fields += 1
      end
    end
    assert_operator fields, :>, 100
  end

  test "a form takes autocomplete where Rails would drop it" do
    view = ApplicationController.new.tap { |it| it.request = ActionDispatch::TestRequest.create }.view_context
    assert_match 'autocomplete="off"', view.form_with(url: "/") { }
    assert_match 'autocomplete="on"', view.form_with(url: "/", autocomplete: "on") { }
    assert_match(/id="a"[^>]*autocomplete="off"|autocomplete="off"[^>]*id="a"/, view.form_with(url: "/", html: { id: "a" }) { })
  end

  private
    def check(person)
      get check_session_path(person: person)
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_includes %w[yes no], response.body
      response.body
    end
end
