require "application_system_test_case"

# The default columns of each list fit a laptop screen, with long values cut
# short rather than pushing columns out of sight.
class ListWidthsTest < ApplicationSystemTestCase
  LONG = "Extraordinarily Long Name That Keeps Going On".freeze

  setup do
    company = Company.create!(name: "#{LONG} Holdings International", website: "https://www.an-extremely-long-company-domain-name.example.com",
      phone: "+1 (555) 010-9999 ext. 1234", address: "12345 Very Long Boulevard Name, Suite 6789, Springfield Township", tag_list: "wholesale, priority-account, northeast-region", owner: users(:owner))
    contact = Contact.create!(first_name: "Maximiliana-Alexandra", last_name: "Featherstonehaugh-Worthington", company: company,
      title: "Senior Vice President of Strategic Partnerships", email: "maximiliana.featherstonehaugh-worthington@an-extremely-long-company-domain-name.example.com",
      phone: "+1 (555) 010-9999 ext. 1234", tag_list: "decision-maker, priority-account, northeast-region", owner: users(:owner))
    Deal.create!(name: "#{LONG} multi-year renewal and expansion", contact: contact, company: company, value: 1_234_567.89,
      pipeline: pipelines(:default), stage: stages(:lead), owner: users(:owner), tag_list: "renewal, strategic-account, northeast-region")

    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  teardown { page.driver.browser.manage.window.resize_to(1400, 900) }

  test "the default columns of contacts, companies and deals fit at 1280 and 1366 px" do
    [ 1280, 1366 ].each do |width|
      page.driver.browser.manage.window.resize_to(width, 900)
      { contacts_path => "Contacts", companies_path => "Companies", deals_path => "Deals" }.each do |path, title|
        visit path
        assert_selector "h1", text: title
        assert_selector "tr.table__row--clickable", minimum: 1
        cut = page.evaluate_script(<<~JS)
          (() => {
            const wrap = document.querySelector(".table-wrap").getBoundingClientRect()
            return [...document.querySelectorAll(".table thead th")]
              .filter(th => th.getBoundingClientRect().right > wrap.right + 0.5)
              .map(th => th.textContent.trim())
          })()
        JS
        assert_empty cut, "#{title} at #{width} px cuts off #{cut.join(', ')}"
        assert_no_selector ".table thead th", text: /\AUpdated\z/
      end
    end
  end

  test "a long cell ends in an ellipsis and keeps the full value in its title" do
    page.driver.browser.manage.window.resize_to(1280, 900)
    visit contacts_path
    email = "maximiliana.featherstonehaugh-worthington@an-extremely-long-company-domain-name.example.com"
    clip = find("td[data-label='Email'] .table__clip[title='#{email}'] .table__clip-text > span")
    assert page.evaluate_script("arguments[0].scrollWidth > arguments[0].clientWidth", clip)
    assert_equal "ellipsis", page.evaluate_script("getComputedStyle(arguments[0]).textOverflow", clip)
  end

  test "Updated is still a sort, and a view can show it" do
    visit contacts_path(sort: "updated_at", dir: "desc")
    assert_selector ".table thead th[aria-sort='descending']", text: "Updated"
  end

  test "with more columns than fit, the table scrolls under an edge shadow" do
    page.driver.browser.manage.window.resize_to(1280, 900)
    view = SavedView.create!(shared: true, record_type: "Deal", name: "Wide",
      columns: %w[name contact stage value owner tags status lost_reason expected_close_on closed_at updated_at last_activity_at])
    visit deals_path(saved_view: view.key)
    assert_selector ".table thead th", text: "Last activity"
    shade = ->(side) { page.evaluate_script("+getComputedStyle(document.querySelector('.table-wrap'), '::#{side}').opacity") }
    assert page.evaluate_script("(w => w.scrollWidth > w.clientWidth)(document.querySelector('.table-wrap'))")
    assert_operator shade.call("after"), :>, 0.5
    assert_operator shade.call("before"), :<, 0.1
    page.execute_script("(w => w.scrollLeft = w.scrollWidth)(document.querySelector('.table-wrap'))")
    assert eventually { shade.call("before") > 0.5 && shade.call("after") < 0.1 }, "the shadow moves to the start edge"

    visit deals_path
    assert_operator shade.call("after"), :<, 0.1
  end

  test "ticking a row does not move the table" do
    page.driver.browser.manage.window.resize_to(1280, 900)
    visit contacts_path
    top = -> { page.evaluate_script("document.querySelector('.table tbody tr').getBoundingClientRect().top") }
    before = top.call
    find("tr.table__row--clickable", text: "Jordan Ellis").find(".bulk-check").click
    assert_selector ".bulk-bar", text: "1 contact selected"
    assert_in_delta before, top.call, 0.5
  end

  test "every sortable header shows a quiet arrow on hover; the sorted one keeps a solid one" do
    page.driver.browser.manage.window.resize_to(1280, 900)
    visit contacts_path
    opacity = ->(text) { page.evaluate_script("+getComputedStyle([...document.querySelectorAll('.table__sort')].find(a => a.textContent.trim() == '#{text}').querySelector('.icon')).opacity") }
    assert_equal 1.0, opacity.call("Name")
    assert_selector "th[aria-sort='ascending']", text: "Name"
    assert_equal 0.0, opacity.call("Email")
    find(".table__sort", text: "Email").hover
    assert_operator opacity.call("Email"), :>, 0.2
  end

  test "with the auto-dealer sample at 1280 px, the longest email, a 40-character deal name and every stage show whole" do
    before = Contact.pluck(:id)
    Rapport::Packs::Installer.install(Rails.root.join("packs/auto-dealer"), sample: true, owner: users(:owner), primary: true)
    name = "Northstar fleet renewal for spring 2027".ljust(40, "!")
    Deal.create!(name: name, contact: contacts(:jordan), value: 125_000, owner: users(:owner),
      pipeline: Pipeline.current, stage: Pipeline.current.offered_stages.first)
    page.driver.browser.manage.window.resize_to(1280, 900)
    cut = ->(selector) { page.evaluate_script("[...document.querySelectorAll(#{selector.to_json})].filter(e => e.scrollWidth > e.clientWidth).map(e => e.textContent.trim())") }

    longest = Contact.active.where.not(id: before).where.not(email: nil).pluck(:email).max_by(&:length)
    assert_operator longest.length, :>=, 30
    visit contacts_path(sort: "email", dir: "asc", f: [ "email|eq|#{longest}" ])
    assert_selector "td[data-label='Email']", text: longest
    assert_empty cut.call("td[data-label='Email'] .table__clip-text > span, .table__name > span:last-child")

    visit deals_path
    assert_selector "a.table__name", text: name
    assert_empty cut.call("a.table__name > span:last-child"), "deal names are cut"
    assert_empty cut.call(".stage-label"), "stage names are cut"
  end

  test "on a phone a long name ends in an ellipsis at the row's edge" do
    Contact.create!(first_name: "Bartholomew-Maximilian Alexander", last_name: "Featherstonehaugh-Worthington-Smythe")
    page.driver.browser.manage.window.resize_to(390, 844)
    visit contacts_path
    row = find("tr.table__row--clickable", text: "Bartholomew")
    name = row.find(".table__name > span:last-child")
    assert page.evaluate_script("arguments[0].scrollWidth > arguments[0].clientWidth", name)
    assert_equal "ellipsis", page.evaluate_script("getComputedStyle(arguments[0]).textOverflow", name)
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert_in_delta row.evaluate_script("this.getBoundingClientRect().right"), name.evaluate_script("this.getBoundingClientRect().right"), 2,
      "the name runs to the row's edge"
  end

  test "on a phone a 22-character name shows whole, with or without a long email beside it" do
    Contact.create!(first_name: "Fitzgerald", last_name: "Applewhites")
    Contact.create!(first_name: "Cuthbertine", last_name: "Brackenrig", company: companies(:northstar),
      email: "cuthbertine.brackenrig@an-extremely-long-domain.example.com")
    page.driver.browser.manage.window.resize_to(390, 844)
    visit contacts_path
    [ "Fitzgerald Applewhites", "Cuthbertine Brackenrig" ].each do |full|
      assert_equal 22, full.length
      name = find("tr.table__row--clickable", text: full).find(".table__name > span:last-child")
      assert page.evaluate_script("arguments[0].scrollWidth <= arguments[0].clientWidth", name), "#{full} is cut"
    end
  end

  private
    # The scroll timeline updates on the next frame, after the script returns.
    def eventually(seconds: 2)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      until (ok = yield) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        sleep 0.05
      end
      ok
    end
end
