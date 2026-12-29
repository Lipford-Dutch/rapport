require "test_helper"

class ImportsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:member)) }

  teardown do
    Rapport::Importer::Upload.find(token)&.destroy if @cleanup
    FileUtils.rm_f(@written) if @written
  end

  def upload(name = "contacts.csv", record_type: "Contact", content: nil)
    @cleanup = true
    file = if content
      path = Rails.root.join("tmp", "import-test-#{SecureRandom.hex(4)}-#{name}")
      File.binwrite(path, content)
      @written = path
      Rack::Test::UploadedFile.new(path, "text/csv", true)
    else
      fixture_file_upload(name, "text/csv")
    end
    post import_path, params: { record_type: record_type, file: file }
  end

  def token
    session[:import_token]
  end

  test "walks upload, mapping, preview and run" do
    get new_import_path(record_type: "Contact")
    assert_response :success
    assert_select "ol.stepper li[aria-current=step]", /Upload/

    upload
    assert_redirected_to mapping_import_path
    assert Rapport::Importer::Upload.find(token)

    get mapping_import_path
    assert_response :success
    assert_select "select#columns_0 option[selected][value=external_id]"
    assert_select ".chip--key:not([hidden])", count: 2 # External ID and Email
    assert_select ".import-mapping__fields dd", text: "Riley"

    columns = { "0" => "external_id", "1" => "first_name", "2" => "last_name", "3" => "email", "6" => "company", "7" => "tags", "8" => "custom.account_tier" }
    patch mapping_import_path, params: { columns: columns }
    assert_redirected_to preview_import_path

    assert_no_difference -> { Contact.count } do
      get preview_import_path
    end
    assert_select ".import-counts dd", text: "3"
    assert_select "form[action=?] button", run_import_path, text: "Import 4 contacts"

    upload_dir = Rapport::Importer::Upload.find(token).dir
    assert_difference -> { Contact.count }, 3 do
      post run_import_path
    end
    assert_response :success
    assert_select ".flash", /3 created, 1 updated, 0 unchanged, 0 skipped/
    assert_nil Contact.find_by!(external_id: "cont-1001").phone, "an unmapped column is not imported"
    assert_not upload_dir.exist?
    assert_nil token

    # Re-importing the same file reports unchanged rows in preview and done.
    upload
    patch mapping_import_path, params: { columns: columns }
    get preview_import_path
    counts = css_select(".import-counts div").to_h { |div| [ div.at("dt").text, div.at("dd").text.strip ] }
    assert_equal({ "To create" => "0", "To update" => "0", "Unchanged" => "4", "Skipped with errors" => "0" }, counts)
    assert_select "p", text: /Nothing to import: every row matches/
    assert_select "form[action=?] button", run_import_path, count: 0
  end

  test "bad rows are listed by line in the preview" do
    upload("contacts_bad.csv")
    get preview_import_path
    assert_select ".import-errors tbody tr", 5
    assert_select ".import-errors td", text: "Account tier is not included in the list"
  end

  test "a mapping that uses a field twice is refused" do
    upload
    patch mapping_import_path, params: { columns: { "0" => "first_name", "1" => "first_name" } }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", /2 columns map to first_name/
  end

  test "rejects a file that is not UTF-8 CSV or is too large" do
    upload("latin.csv", content: "Name\nJos\xE9\n".b)
    assert_response :unprocessable_entity
    assert_select ".flash--alert", /not UTF-8/
    assert_nil token

    post import_path, params: { record_type: "Contact" }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", /Choose a CSV file/

    upload("big.csv", content: "a" * (Rapport::Importer::CsvFile::MAX_BYTES + 1))
    assert_select ".flash--alert", /larger than 10 MB/
  end

  test "imports companies and deals" do
    upload("companies.csv", record_type: "Company", content: "External ID,Name,Region\nco-1,Kestrel Labs,West\n")
    post run_import_path
    assert_equal "West", Company.find_by!(external_id: "co-1").custom_values["region"]

    upload("deals.csv", record_type: "Deal", content: "External ID,Name,Contact external id,Amount\nd-1,Kestrel pilot,cont-maya,900\n")
    post run_import_path
    assert_equal users(:member), Deal.find_by!(external_id: "d-1").owner, "the member importing owns new deals"
  end

  test "steps without an upload go back to the start, and cancel cleans up" do
    get mapping_import_path
    assert_redirected_to new_import_path

    upload
    dir = Rapport::Importer::Upload.find(token).dir
    delete import_path
    assert_redirected_to contacts_path
    assert_not dir.exist?
  end

  test "detects semicolon and tab separators and shows which separator was read on the mapping step" do
    upload("eu.csv", content: "First name;Last name;Email\nClara;Vance;clara@x.example\n")
    get mapping_import_path
    assert_response :success
    assert_match "semicolon-separated", response.body
    assert_select "select#columns_0 option[selected][value=first_name]"
    assert_difference -> { Contact.where(email: "clara@x.example").count }, 1 do
      post run_import_path
    end

    upload("tab.tsv", content: "First name\tLast name\tEmail\nNora\tHale\tnora@x.example\n")
    get mapping_import_path
    assert_response :success
    assert_match "tab-separated", response.body
    assert_difference -> { Contact.where(email: "nora@x.example").count }, 1 do
      post run_import_path
    end
  end

  test "lists export as CSV with the current filter, sort and columns" do
    get contacts_path(format: :csv, sort: "name", dir: "desc", cols: [ "account_tier" ])
    assert_response :success
    assert_equal "text/csv; charset=utf-8", response.media_type + "; charset=" + response.charset
    assert_match(/attachment; filename="contacts-\d{4}-\d{2}-\d{2}.csv"/, response.headers["Content-Disposition"])
    rows = CSV.parse(response.body, headers: true)
    assert_equal %w[Patel Ellis], rows.map { |r| r["last_name"] }
    assert_equal "custom.account_tier", rows.headers.last

    get contacts_path(format: :csv, tag: "wholesale")
    assert_equal %w[201], CSV.parse(response.body, headers: true).map { |r| r["id"] }

    get companies_path(format: :csv, archived: "1")
    assert_equal %w[103], CSV.parse(response.body, headers: true).map { |r| r["id"] }

    get deals_path(format: :csv, view: "won")
    assert_equal %w[302], CSV.parse(response.body, headers: true).map { |r| r["id"] }

    get tasks_path(format: :csv, view: "open")
    assert_equal Task.open.ordered.pluck(:id).map(&:to_s), CSV.parse(response.body, headers: true).map { |r| r["id"] }
  end

  test "export follows the current saved view and any chips added on top" do
    contacts(:maya).update_columns(email: nil)
    view = saved_views(:with_email)
    view.update!(columns: [ "custom:account_tier" ])

    get contacts_path(format: :csv, saved_view: "with_email")
    rows = CSV.parse(response.body, headers: true)
    assert_equal %w[201], rows.map { |r| r["id"] }
    assert_equal "custom.account_tier", rows.headers.last

    get contacts_path(format: :csv, saved_view: "with_email", f: [ "last_name|eq|Nobody" ])
    assert_equal 0, CSV.parse(response.body, headers: true).size

    get deals_path(format: :csv, saved_view: "high_value")
    expected = Deal.active.open.where(pipeline: pipelines(:default)).where("value > 4000").order(value: :desc).pluck(:id).map(&:to_s)
    assert_equal expected, CSV.parse(response.body, headers: true).map { |r| r["id"] }

    get contacts_path(saved_view: "with_email")
    export = css_select("a[download]").find { |a| a.text.strip == "Export CSV" }
    assert_includes URI(export["href"]).query, "saved_view=with_email"
  end

  test "list pages show Export and Import controls" do
    get contacts_path(tag: "vip")
    export = css_select("a[download]").find { |a| a.text.strip == "Export CSV" }
    assert_equal "/contacts.csv", URI(export["href"]).path
    assert_includes URI(export["href"]).query, "tag=vip"
    assert_select "a[href=?]", new_import_path(record_type: "Contact"), text: "Import CSV"
  end

  test "double-submitted import with the same upload token imports records only once" do
    upload("no_ext.csv", content: "First name,Last name\nAda,Lovelace\n")
    get preview_import_path
    assert_response :success
    assert_select "form#import-run-form button[data-disable-with='Importing...']", text: "Import 1 contact"

    cookie_header = request.headers["Cookie"]
    test_case = self
    second_status = nil
    second_location = nil
    triggered = false

    runner_call = Rapport::Importer::Runner.instance_method(:call)
    Rapport::Importer::Runner.define_method(:call) do
      unless triggered
        triggered = true
        other = test_case.open_session
        other.post test_case.run_import_path, headers: { "Cookie" => cookie_header }
        second_status = other.response.status
        second_location = other.response.location
      end
      runner_call.bind_call(self)
    end

    begin
      assert_difference -> { Contact.where(first_name: "Ada", last_name: "Lovelace").count }, 1 do
        post run_import_path
      end
      assert_response :success
      assert_includes [ 302, 303 ], second_status
      assert_equal new_import_url, second_location
    ensure
      Rapport::Importer::Runner.define_method(:call, runner_call)
    end
  end

  test "concurrent claim on the same upload succeeds only once" do
    upload("race.csv", content: "First name,Last name\nGrace,Hopper\n")
    first_ref = Rapport::Importer::Upload.find(token)
    second_ref = Rapport::Importer::Upload.find(token)

    claimed = first_ref.claim
    assert_not_nil claimed
    assert_nil second_ref.claim
    assert_nil Rapport::Importer::Upload.find(token)
  ensure
    claimed&.destroy
  end

  test "an import that crosses the sweep cutoff before its CSV is read still runs" do
    assert_imports_through_a_sweep(Rapport::Importer::Upload, :claim, after: true)
  end

  test "an import that crosses the sweep cutoff while it runs still shows its report" do
    assert_imports_through_a_sweep(Rapport::Importer::Runner, :call)
  end

  test "while someone's import runs, another person's fresh upload imports and an expired one must be uploaded again" do
    { fresh: 1, expired: 0 }.each do |age, imported|
      other = open_session
      other.post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
      other.post import_path, params: { record_type: "Contact", file: csv_of("Grace #{age}") }
      other.get preview_import_path
      assert_equal 200, other.response.status
      others_dir = Rapport::Importer::Upload.root.join(other.session[:import_token])

      post import_path, params: { record_type: "Contact", file: csv_of("Ada #{age}") }
      get preview_import_path
      mine = during_first_import do
        File.utime(2.days.ago.to_time, 2.days.ago.to_time, others_dir) if age == :expired
        other.post run_import_path
      end

      assert_equal 200, mine
      assert_equal 1, Contact.where(first_name: "Ada #{age}").count
      assert_equal imported, Contact.where(first_name: "Grace #{age}").count, age
      if age == :expired
        assert_equal new_import_url, other.response.location
        assert_equal "Upload a CSV file to start an import.", other.flash[:alert]
        get new_import_path
      else
        assert_equal 200, other.response.status
      end
      assert_not others_dir.exist?, "the #{age} upload is gone once nothing uses it"
    end
  end

  test "signing in and importing work in a folder that cannot hold locks" do
    without_import_locks { assert_signs_in_and_imports("Ada") }
  end

  test "signing in and importing work when the lock file cannot be opened" do
    lock = Rapport::Importer::Upload.root.join(Rapport::Importer::Upload::LOCK)
    FileUtils.rm_f(lock)
    FileUtils.mkdir_p(lock)
    assert_signs_in_and_imports("Grace")
  ensure
    FileUtils.rm_rf(lock)
  end

  private
    def assert_signs_in_and_imports(first_name)
      FileUtils.mkdir_p(Rapport::Importer::Upload.root)
      delete session_path
      post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
      assert_redirected_to root_url
      post import_path, params: { record_type: "Contact", file: csv_of(first_name) }
      get preview_import_path
      assert_response :success
      assert_difference(-> { Contact.where(first_name: first_name).count }) { post run_import_path }
      assert_response :success
    end

    def csv_of(first_name)
      Rack::Test::UploadedFile.new(StringIO.new("First name,Last name\n#{first_name},Example\n"), "text/csv", original_filename: "people.csv")
    end

    # Runs this session's import, and the block from inside it, once, in a
    # thread of its own as on a server. Returns the import's status.
    def during_first_import(&block)
      original = Rapport::Importer::Runner.instance_method(:call)
      waiting = block
      Rapport::Importer::Runner.define_method(:call) do
        now, waiting = waiting, nil
        Thread.new(&now).join if now
        original.bind_call(self)
      end
      post run_import_path
      response.status
    ensure
      Rapport::Importer::Runner.define_method(:call, original)
    end

    # Runs an import in which the upload turns a day old, and someone else signs
    # in (which sweeps), just before or after the given method.
    def assert_imports_through_a_sweep(owner, name, after: false)
      upload("no_ext.csv", content: "First name,Last name\nAda,Lovelace\n")
      claimed_dir = Rapport::Importer::Upload.root.join("#{token}.claimed")
      sweep = lambda do
        old = 2.days.ago.to_time
        File.utime(old, old, claimed_dir)
        open_session.post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
      end

      original = owner.instance_method(name)
      owner.define_method(name) do
        sweep.call unless after
        original.bind_call(self).tap { sweep.call if after }
      end
      assert_difference -> { Contact.where(first_name: "Ada", last_name: "Lovelace").count }, 1 do
        post run_import_path
      end
      assert_response :success
      assert_select ".flash", /1 created/
      assert_not claimed_dir.exist?
    ensure
      owner.define_method(name, original) if original
    end
end
