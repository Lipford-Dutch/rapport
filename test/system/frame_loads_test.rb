require "application_system_test_case"

# A frame shows the answer to what was asked for last (app/javascript/frame_loads.js).
# In each test a first load is being drawn when a second is asked for, whose answer
# is held back until the person has gone on to something else.
class FrameLoadsTest < ApplicationSystemTestCase
  setup do
    Rapport::Search.rebuild!
    sign_in users(:owner)
    @contact = contacts(:jordan)
  end

  test "the quick search shows results for what is in the box" do
    visit contacts_path
    find("body").send_keys("/")
    during_the_drawing_of("#search_results", hold: "q=harbor", first: -> { fill_in "global-search", with: "pricing" }) do
      fill_in "global-search", with: "harbor"
    end
    assert_selector "a.search-result", text: "Call · Jordan Ellis"

    fill_in "global-search", with: "maya"
    assert_selector "a.search-result", text: "Maya Patel"
    assert_no_selector ".search-group__title", text: "Companies"
    answer_the_held_load
    assert_selector "a.search-result", text: "Maya Patel"
    assert_no_selector ".search-group__title", text: "Companies", wait: 0
  end

  test "the template preview shows the template chosen last" do
    third = MessageTemplate.create!(name: "Thank you", kind: "message", body: "Thank you, Jordan.")
    visit contact_path(@contact)
    during_the_drawing_of(preview, hold: template_path(:follow_up), first: -> { choose_template "Introduction email" }) do
      choose_template "Follow-up check-in"
    end
    assert_selector "#{preview} strong", text: "Introduction email"

    choose_template third.name
    assert_selector "#{preview} strong", text: third.name
    answer_the_held_load
    assert_selector "#{preview} strong", text: third.name
  end

  test "a template preview that was closed stays closed" do
    visit contact_path(@contact)
    during_the_drawing_of(preview, hold: template_path(:follow_up), first: -> { choose_template "Introduction email" }) do
      choose_template "Follow-up check-in"
    end
    assert_selector "#{preview} strong", text: "Introduction email"

    find("#{preview} [aria-label='Close template']").click
    assert_no_selector ".template-preview"
    answer_the_held_load
    assert_no_selector ".template-preview", wait: 0
  end

  # Its answer is there and about to be drawn when the preview before it is closed.
  test "a template preview does not come back when it is closed as the next is drawn" do
    visit contact_path(@contact)
    choose_template "Introduction email"
    assert_selector "#{preview} strong", text: "Introduction email"
    hold_drawing_of(preview, first: -> { choose_template "Follow-up check-in" }) do
      find("#{preview} [aria-label='Close template']").click
      assert_no_selector ".template-preview"
    end
    assert_no_selector ".template-preview", wait: 0

    choose_template "Follow-up check-in"
    assert_selector "#{preview} strong", text: "Follow-up check-in"
  end

  test "the note about a contact already here is about what the form says now" do
    visit new_contact_path
    during_the_drawing_of("#duplicates", hold: "phone=555", first: -> { leave "Email", @contact.email }) do
      leave "Phone", @contact.phone
    end
    assert_selector "#duplicates .duplicate-note", text: "Jordan Ellis"

    leave "Phone", ""
    leave "Email", contacts(:maya).email
    assert_selector "#duplicates .duplicate-note", text: "Maya Patel"
    answer_the_held_load
    assert_selector "#duplicates .duplicate-note", text: "Maya Patel"
    assert_no_selector "#duplicates .duplicate-note", text: "Jordan Ellis", wait: 0
  end

  # Turbo asks for a link's page when the pointer rests on it.
  test "a template asked for by resting on it does not replace the one chosen after it" do
    visit contact_path(@contact)
    hold_load template_path(:follow_up)
    find(".composer__templates summary").click
    find("[data-template-picker-target=choice]", text: "Follow-up check-in").hover
    assert_selector "body[data-held=waiting]"
    find("[data-template-picker-target=choice]", text: "Follow-up check-in").click

    choose_template "Introduction email"
    assert_selector "#{preview} strong", text: "Introduction email"
    answer_the_held_load
    assert_selector "#{preview} strong", text: "Introduction email"
  end

  test "a field that was saved does not go back to its form" do
    visit contact_path(@contact)
    field = "#" + find("a[aria-label='Edit Title']").find(:xpath, "ancestor::turbo-frame")[:id]
    edit = -> { find("a[aria-label='Edit Title']").click }
    during_the_drawing_of(field, hold: "field=title", skip: 1, first: edit) do
      a_moment_later
      edit.call
    end
    a_moment_later
    within(field) do
      fill_in "Title", with: "Director"
      click_button "Save"
    end
    assert_selector "#{field} a[aria-label='Edit Title']", text: "Director"
    answer_the_held_load
    assert_selector "#{field} a[aria-label='Edit Title']", text: "Director"
    assert_no_selector "#{field} form", wait: 0
  end

  test "a closed preview stays empty through three answers" do
    third = MessageTemplate.create!(name: "Thank you", kind: "message", body: "Thanks!")
    visit contact_path(@contact)
    page.execute_script(<<~JS, find(preview, visible: :all))
      arguments[0].addEventListener("turbo:frame-load", () => document.body.dataset.preview = "drawn", { once: true })
    JS
    choose_template third.name
    assert_selector "body[data-preview=drawn]"
    assert_selector "#{preview} strong", text: third.name
    page.execute_script(<<~JS, find(preview), template_path(:follow_up))
      const [ frame, followUp ] = arguments
      let answers = 0
      frame.addEventListener("turbo:before-fetch-response", () => document.body.dataset.answers = ++answers)
      // Both answers wait on the first drawing. Wait for the one Turbo actually puts in the frame.
      frame.addEventListener("turbo:frame-render", ({ detail }) => {
        if (detail.fetchResponse.location.pathname === followUp) {
          frame.addEventListener("turbo:frame-load", () => document.body.dataset.followUp = "drawn", { once: true })
        }
      })
    JS
    hold_drawing_of(preview, first: -> { choose_template "Introduction email" }) do
      choose_template "Follow-up check-in"
      assert_selector "body[data-answers='2']"
      choose_template third.name
      assert_selector "body[data-answers='3']"
      find("#{preview} [aria-label='Close template']").click
    end
    assert_selector "body[data-follow-up=drawn]"
    assert_no_selector "#{preview} .template-preview", visible: :all, wait: 0
  end

  test "the saved field stands when Cancel answers last" do
    visit contact_path(@contact)
    field = "#" + find("a[aria-label='Edit Title']").find(:xpath, "ancestor::turbo-frame")[:id]
    page.execute_script(<<~JS, find(field))
      arguments[0].addEventListener("turbo:frame-load", () => document.body.dataset.edit = "drawn", { once: true })
    JS
    find("a[aria-label='Edit Title']").click
    assert_selector "body[data-edit=drawn]"
    within(field) { fill_in "Title", with: "Director" }
    page.execute_script(<<~JS, find(field))
      const [ frame ] = arguments
      const send = window.fetch
      window.fetch = async (input, options) => {
        if (options.method !== "GET") {
          document.body.dataset.save = "waiting"
          await new Promise(resolve => window.save = resolve)
          return send(input, options)
        }
        const answer = await send(input, options)
        window.oldTitle = (await answer.clone().text()).includes("Operations Manager")
        document.body.dataset.cancel = "waiting"
        await new Promise(resolve => window.cancelLoad = resolve)
        if (options.signal.aborted) document.body.dataset.cancel = "aborted"
        options.signal.throwIfAborted()
        return answer
      }
      frame.addEventListener("turbo:frame-load", () => document.body.dataset.saved = "drawn", { once: true })
    JS
    within(field) { click_button "Save" }
    assert_selector "body[data-save=waiting]"
    a_moment_later
    within(field) { click_link "Cancel" }
    assert_selector "body[data-cancel=waiting]"
    assert page.evaluate_script("window.oldTitle")
    page.execute_script("window.save()")
    assert_selector "body[data-saved=drawn]"
    assert_selector "#{field} a", text: "Director"
    page.execute_script(<<~JS, find(field))
      const [ frame ] = arguments
      frame.addEventListener("turbo:frame-load", () => document.body.dataset.cancel = "drawn", { once: true })
      window.cancelLoad()
    JS
    assert_selector "body:is([data-cancel=drawn], [data-cancel=aborted])"
    assert_equal "Director", find("#{field} a").text
  end

  private
    def preview = "#template_preview_contact_#{@contact.id}"
    def template_path(name) = contact_message_template_path(@contact, message_templates(name))

    def choose_template(name)
      find(".composer__templates summary").click
      find("[data-template-picker-target=choice]", text: name).click
    end

    def leave(field, text)
      fill_in field, with: text
      find_field(field).send_keys(:tab)
    end

    # Does the first thing, and the block while the answer to it is being drawn. In
    # the block something else is asked for, whose answer is held.
    def during_the_drawing_of(frame, hold:, first:, skip: 0)
      hold_load hold, skip: skip
      hold_drawing_of(frame, first: first) do
        yield
        assert_selector "body[data-held=waiting]"
      end
    end

    def hold_drawing_of(frame, first:)
      page.execute_script(<<~JS, find(frame, visible: :all))
        const [ frame ] = arguments
        const draw = window.requestAnimationFrame.bind(window)
        const held = []
        frame.addEventListener("turbo:before-frame-render", () => {
          window.requestAnimationFrame = (done) => held.push(done)
          document.body.dataset.drawing = "held"
        }, { once: true })
        window.finishDrawing = () => {
          frame.addEventListener("turbo:frame-load", () => document.body.dataset.drawing = "done", { once: true })
          window.requestAnimationFrame = draw
          held.forEach(draw)
        }
      JS
      first.call
      assert_selector "body[data-drawing=held]"
      yield
      page.execute_script("window.finishDrawing()")
      assert_selector "body[data-drawing=done]"
    end

    # Holds the request whose address has this in it, after so many of them.
    def hold_load(address, skip: 0)
      page.execute_script(<<~JS, address, skip)
        let [ address, skip ] = arguments
        const send = window.fetch
        window.fetch = async (input, options) => {
          if (!String(input.url || input).includes(address) || skip-- > 0) return send(input, options)
          window.fetch = send
          document.body.dataset.held = "waiting"
          await new Promise((answer) => window.answerHeld = answer)
          try {
            return await send(input, options)
          } finally {
            // By then Turbo has drawn it, if it was going to.
            let drawings = 5 // Turbo waits for three
            const drawn = () => drawings-- > 0 ? requestAnimationFrame(drawn) : document.body.dataset.held = "answered"
            drawn()
          }
        }
      JS
    end

    def answer_the_held_load
      page.execute_script("window.answerHeld()")
      assert_selector "body[data-held=answered]"
    end
end
