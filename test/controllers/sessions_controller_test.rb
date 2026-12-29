require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "new renders sign-in page" do
    get new_session_path
    assert_response :success
    assert_select "h1", "Sign in"
  end

  test "create signs in an active user" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_redirected_to root_url
    assert cookies[:rapport_sign_in].present?
  end

  test "create rejects invalid credentials" do
    post session_path, params: { email_address: users(:owner).email_address, password: "wrongpassword" }
    assert_redirected_to new_session_path
    assert cookies[:rapport_sign_in].blank?
  end

  test "create rejects deactivated user" do
    post session_path, params: { email_address: users(:deactivated_member).email_address, password: "password123" }
    assert_redirected_to new_session_path
    assert cookies[:rapport_sign_in].blank?
  end

  test "deactivating a signed-in user invalidates their session" do
    member = users(:member)
    sign_in_as(member)
    get contacts_path
    assert_response :success

    member.deactivate!
    get contacts_path
    assert_redirected_to new_session_path
  end

  test "destroy signs out" do
    sign_in_as(users(:owner))
    delete session_path
    assert_redirected_to new_session_path
    assert cookies[:rapport_sign_in].blank?
  end

  test "signing out ends the session, so its saved cookie opens nothing" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    saved = cookies[:rapport_sign_in]
    session = users(:owner).sessions.last
    delete session_path
    assert_not Session.exists?(session.id)

    cookies[:rapport_sign_in] = saved
    get contacts_path
    assert_redirected_to new_session_path
  end

  test "the session cookie is HttpOnly and SameSite=Lax" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    cookie = Array(response.headers["set-cookie"]).join("\n").downcase
    assert_match(/rapport_sign_in=[^\n]*httponly/, cookie)
    assert_match(/rapport_sign_in=[^\n]*samesite=lax/, cookie)
  end

  # The test cache is a null store; count in memory here. accept.sh checks the
  # same limit against Solid Cache in a production server.
  test "sign-in attempts past the limit get 429" do
    store = ActiveSupport::Cache::MemoryStore.new
    limiter = SessionsController.cache_store
    limiter.singleton_class.define_method(:increment) { |*args, **options| store.increment(*args, **options) }
    10.times do
      post session_path, params: { email_address: users(:owner).email_address, password: "wrongpassword" }
      assert_redirected_to new_session_path
    end
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_response :too_many_requests
    assert_select "[role=alert]", /Too many sign-in attempts/
    assert cookies[:rapport_sign_in].blank?
  ensure
    limiter.singleton_class.remove_method(:increment)
  end

  test "the limit follows the account when the address changes" do
    store = ActiveSupport::Cache::MemoryStore.new
    limiter = SessionsController.cache_store
    limiter.singleton_class.define_method(:increment) { |*args, **options| store.increment(*args, **options) }
    10.times do |n|
      post session_path, params: { email_address: " Owner@Example.com ", password: "wrongpassword" },
        headers: { "X-Forwarded-For" => "198.51.100.#{n + 1}" }
      assert_redirected_to new_session_path
    end
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" },
      headers: { "X-Forwarded-For" => "198.51.100.99" }
    assert_response :too_many_requests

    post session_path, params: { email_address: users(:member).email_address, password: "password123" },
      headers: { "X-Forwarded-For" => "198.51.100.98" }
    assert_redirected_to root_url
  ensure
    limiter.singleton_class.remove_method(:increment)
  end

  test "a session whose member is no longer active is refused and removed" do
    member = users(:member)
    sign_in_as(member)
    session_id = Current.session.id
    member.update_columns(deactivated_at: Time.current)

    get contacts_path
    assert_redirected_to new_session_path
    assert_not Session.exists?(session_id)
  end

  test "signing in and out empties the cookie session" do
    sign_in_as(users(:owner))
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/contacts.csv"), "text/csv")
    post import_path, params: { record_type: "Contact", file: file }
    assert_redirected_to mapping_import_path
    token = session[:import_token]
    assert Rapport::Importer::Upload.find(token)

    delete session_path
    assert_nil Rapport::Importer::Upload.find(token)

    post session_path, params: { email_address: users(:member).email_address, password: "password123" }
    get mapping_import_path
    assert_redirected_to new_import_path
  end

  test "sign-in drops what an earlier visitor left in the cookie session" do
    sign_in_as(users(:owner))
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/contacts.csv"), "text/csv")
    post import_path, params: { record_type: "Contact", file: file }
    token = session[:import_token]

    post session_path, params: { email_address: users(:member).email_address, password: "password123" }
    assert_redirected_to root_url
    assert_nil session[:import_token]
    get mapping_import_path
    assert_redirected_to new_import_path
  ensure
    Rapport::Importer::Upload.find(token)&.destroy
  end

  test "sign-in still returns to the page that asked for it" do
    get companies_path
    assert_redirected_to new_session_path
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_redirected_to companies_url
  end

  test "a sign-in whose fields are not text is turned away, not an error page" do
    post session_path, params: { email_address: [ "owner@example.com" ], password: { a: 1 } }
    assert_redirected_to new_session_path
    post session_path, params: {}
    assert_redirected_to new_session_path
  end

  test "signing in removes an import the last visitor left behind" do
    sign_in_as(users(:owner))
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/contacts.csv"), "text/csv")
    post import_path, params: { record_type: "Contact", file: file }
    token = session[:import_token]
    assert Rapport::Importer::Upload.find(token)

    post session_path, params: { email_address: users(:member).email_address, password: "password123" }
    assert_nil Rapport::Importer::Upload.find(token)
  end

  test "a background fragment, xhr request or a form post is not where sign-in returns to" do
    get search_path(q: "cedar"), headers: { "Turbo-Frame" => "search_results" }
    assert_redirected_to new_session_path
    get contacts_path, headers: { "X-Requested-With" => "XMLHttpRequest" }
    assert_redirected_to new_session_path
    post contacts_path, params: { contact: { first_name: "X" } }
    assert_redirected_to new_session_path

    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_redirected_to root_url
  end

  test "a prefetch, a stream or a request for something other than a page is not where sign-in returns to" do
    page = "text/html, application/xhtml+xml"
    {
      "Turbo's prefetch of a link under the pointer" => { "Accept" => page, "X-Sec-Purpose" => "prefetch" },
      "a browser's own prefetch" => { "Accept" => page, "Sec-Purpose" => "prefetch;prerender" },
      "a Turbo Stream request" => { "Accept" => "text/vnd.turbo-stream.html, #{page}" },
      "a script's fetch" => { "Accept" => "*/*" },
      "a JSON request" => { "Accept" => "application/json" },
      "an image" => { "Accept" => "image/avif,image/webp,*/*;q=0.8" }
    }.each do |what, headers|
      get search_path, headers: headers
      assert_redirected_to new_session_path, what
      assert_nil session[:return_to_after_authenticating], what
    end
  end

  test "a deep link opened signed out is where sign-in returns to, from the address bar or a link Turbo follows" do
    [ "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8", "text/html, application/xhtml+xml" ].each do |accept|
      get deals_path(pipeline: "long"), headers: { "Accept" => accept }
      assert_redirected_to new_session_path
      post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
      assert_redirected_to deals_url(pipeline: "long")
      delete session_path
    end
  end

  test "a stale CSRF token while signed in redirects back with a message without writing; unauthenticated keeps 422" do
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true

    # Unauthenticated request with a bad token still gets 422.
    post contacts_path, params: { contact: { first_name: "Anon" }, authenticity_token: "stale" }
    assert_response :unprocessable_entity

    # Signed-in user with a stale token gets redirected back with a plain sentence and no write.
    get new_session_path
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post session_path, params: { email_address: users(:owner).email_address, password: "password123", authenticity_token: token }
    assert_redirected_to root_url

    assert_no_difference "Contact.count" do
      post contacts_path,
           params: { contact: { first_name: "Stale" }, authenticity_token: "stale-token" },
           headers: { "HTTP_REFERER" => new_contact_url }
    end
    assert_redirected_to new_contact_url
    assert_equal 303, response.status
    assert_equal "Your session changed; please try again.", flash[:alert]
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "abandoned import uploads are swept at sign-in and when visiting the import page" do
    stale_dir = Rapport::Importer::Upload.root.join(SecureRandom.hex(16))
    FileUtils.mkdir_p(stale_dir)
    File.write(stale_dir.join("data.csv"), "Name\nOld\n")
    old_time = 2.days.ago.to_time
    File.utime(old_time, old_time, stale_dir)

    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_redirected_to root_url
    assert_not stale_dir.exist?, "sign-in sweeps abandoned uploads"

    FileUtils.mkdir_p(stale_dir)
    File.write(stale_dir.join("data.csv"), "Name\nOld\n")
    File.utime(old_time, old_time, stale_dir)

    get new_import_path
    assert_response :success
    assert_not stale_dir.exist?, "visiting /import/new sweeps abandoned uploads"
  ensure
    FileUtils.rm_rf(stale_dir) if stale_dir&.exist?
  end

  test "a cookie from before this version signs nobody in, under either name, and signing in works again" do
    session = users(:owner).sessions.create!
    [ [ "session_id", session.id ], [ "rapport_session_id", session.id ], [ "rapport_session_id", session.id.to_s ],
      [ "session_id", session.cookie_value ], [ "rapport_session_id", session.cookie_value ] ].each do |name, value|
      reset!
      cookies[name] = signed_cookie(name, value)
      get contacts_path
      assert_redirected_to new_session_path, name
      get new_session_path
      assert_response :success, "the sign-in page itself, not another redirect"
      post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
      assert_redirected_to contacts_url
      follow_redirect!
      assert_response :success
    end
  end

  test "signing in and using the session write the cookie under its own name only" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    names = written_cookies
    travel 2.hours
    get contacts_path
    assert_response :success
    names += written_cookies
    assert_equal 2, names.count("rapport_sign_in")
    assert_empty names & %w[ session_id rapport_session_id ]
  end

  test "a cookie needs the session's own secret" do
    session = users(:owner).sessions.create!
    other = users(:member).sessions.create!
    [ "", "wrong", session.secret_digest, other.secret, nil ].each do |secret|
      cookies["rapport_sign_in"] = signed_cookie("rapport_sign_in", [ session.id, secret ])
      get contacts_path
      assert_redirected_to new_session_path, secret.inspect
    end
    assert Session.exists?(session.id), "a wrong secret ends nobody's session"

    cookies["rapport_sign_in"] = signed_cookie("rapport_sign_in", session.cookie_value)
    get contacts_path
    assert_response :success
  end

  test "another app's session_id cookie is ignored and left alone" do
    cookies["session_id"] = "signed-by-another-app--0123"
    get contacts_path
    assert_redirected_to new_session_path

    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    get contacts_path
    assert_response :success
    delete session_path
    assert_equal "signed-by-another-app--0123", cookies["session_id"]
  end

  test "a session lasts 30 days from its last use" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_match(/rapport_sign_in=[^\n]*expires=#{30.days.from_now.utc.strftime("%a, %d %b %Y")}/, Array(response.headers["set-cookie"]).join("\n"))
    get contacts_path
    assert_no_match(/rapport_sign_in/, Array(response.headers["set-cookie"]).join("\n"), "not rewritten on every page")

    2.times do
      travel 29.days
      get contacts_path
      assert_response :success
      assert_match(/rapport_sign_in/, Array(response.headers["set-cookie"]).join("\n"))
    end

    travel 31.days
    get contacts_path
    assert_redirected_to new_session_path, "the cookie has lapsed"
  end

  test "a session unused for 30 days is over even if the browser kept its cookie" do
    sign_in_as(users(:owner))
    session = Current.session
    session.update_columns(updated_at: 31.days.ago)
    get contacts_path
    assert_redirected_to new_session_path
    assert_not Session.exists?(session.id)
  end

  private
    def written_cookies = Array(response.headers["set-cookie"]).flat_map(&:lines).map { |line| line[/\A[^=]+/] }

    def signed_cookie(name, value)
      jar = ActionDispatch::TestRequest.create.cookie_jar
      jar.signed[name] = value
      jar[name]
    end
end
