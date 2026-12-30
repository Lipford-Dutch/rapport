require "application_system_test_case"

# The question asked before something is changed (app/javascript/confirm.js).
class ConfirmTest < ApplicationSystemTestCase
  QUESTION = "Archive 1 company? They can be restored from the Archived list."

  setup do
    sign_in users(:owner)
    visit_loaded companies_path
    find("input[aria-label='Select Harbor Books']").check
    select "Archive", from: "Action"
  end

  test "it is a dialog named by its question, with the focus on Cancel" do
    ask
    dialog = find("dialog.confirm-dialog")
    assert_equal "dialog", dialog.native.aria_role
    assert_equal QUESTION, dialog.native.accessible_name
    assert_equal "Cancel", focused.text

    assert_button "OK", disabled: false
    focused.send_keys :tab
    assert_equal "OK", focused.text
  end

  test "Enter on the open question means no, and the focus goes back to the button" do
    ask
    focused.send_keys :enter
    assert_refused
    assert_equal "Apply", focused.text
  end

  test "Escape means no, and the focus goes back to the button" do
    ask
    focused.send_keys :escape
    assert_refused
    assert_equal "Apply", focused.text
    ask # Nothing of the first is in the way.
  end

  test "a click outside means no, a click on the question nothing" do
    ask
    find(".confirm-dialog__question").click
    assert_selector "dialog.confirm-dialog"

    page.driver.browser.action.move_to_location(5, 5).click.perform
    assert_refused
  end

  test "page shortcuts do nothing while it is open" do
    ask
    find(".confirm-dialog__question").click
    focused.send_keys "/" # Opens the search anywhere else.
    assert_no_selector "dialog[open]:not(.confirm-dialog)"
    assert_selector "dialog.confirm-dialog"
  end

  test "a double click on the button asks and answers nothing" do
    find_button("Apply").double_click
    assert_selector "dialog.confirm-dialog"
    assert_button "OK", disabled: false
    assert_not archived?
  end

  test "OK cannot be pressed at first, when a double click may land on it" do
    asked = page.evaluate_script(<<~JS)
      (() => {
        window.answered = import("confirm").then(({ ask }) => {
          const answer = ask("Sure?", document.querySelector(".bulk-bar [type=submit]"))
          window.disabledAtFirst = document.querySelector("[data-answer=yes]").disabled
          return answer
        })
        return true
      })()
    JS
    assert asked
    assert_selector "dialog.confirm-dialog"
    assert page.evaluate_script("window.disabledAtFirst")
    click_button "OK"
    assert page.evaluate_async_script("window.answered.then(arguments[0])")
    assert_equal "Apply", focused.text # Safari does not focus a button on a click.
  end

  test "a second question while one is open gets no, and leaves the first open" do
    ask
    second = page.evaluate_async_script(<<~JS)
      import("confirm").then(({ ask }) => ask("Another?", document.body)).then(arguments[0])
    JS
    assert_equal false, second
    assert_selector ".confirm-dialog__question", text: QUESTION, count: 1
    click_button "OK"
    assert_text "1 company archived."
  end

  test "a page that is replaced while it is open means no" do
    page.execute_script(<<~JS)
      import("confirm").then(({ ask }) => { window.answered = ask("Sure?", document.querySelector(".bulk-bar [type=submit]")) })
    JS
    assert_selector "dialog.confirm-dialog"
    page.execute_script("window.Turbo.visit('/contacts')")
    assert_current_path contacts_path
    assert_equal false, page.evaluate_async_script("window.answered.then(arguments[0])")
    assert_refused

    go_back
    assert_current_path companies_path
    assert_refused
  end

  test "yes is not taken for a button that has left the page" do
    ask
    page.execute_script("document.querySelector('.bulk-bar').remove()")
    click_button "OK"
    assert_refused
  end

  test "it can ask again after a no" do
    say_no(QUESTION) { click_button "Apply" }
    say_yes(QUESTION) { click_button "Apply" }
    assert_text "1 company archived."
  end

  private
    def ask
      click_button "Apply"
      assert_selector ".confirm-dialog__question", text: QUESTION
    end

    def focused = page.driver.browser.switch_to.active_element

    def assert_refused
      assert_no_selector "dialog.confirm-dialog", visible: :all
      assert_not archived?
    end

    def archived? = companies(:harbor).reload.archived?
end
