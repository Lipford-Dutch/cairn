require "application_system_test_case"

# The [[ link prompt in Lexxy and quick-create actions in the command palette.
class LinksAndPaletteTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @project = projects(:alpha)
  end

  test "typing [[ in the editor offers project items, filters as you type, and inserts a working link" do
    target_doc = Note.write(project: @project, by: @pat, title: "Timber truss spec", body: "<p>2x6 spruce</p>")
    sign_in @pat
    visit project_card_path(@project, cards(:frame_walls))

    within(".comment-form") do
      editor = find("lexxy-editor")
      type_in editor, "See [["
      assert_selector ".lexxy-prompt-menu--visible [role=option]", text: "Timber truss spec"
      type_in editor, "timber truss"
      within(".lexxy-prompt-menu--visible") do
        assert_selector "[role=option]", count: 1
        assert_selector "[role=option][aria-selected]", text: "Timber truss spec"
      end
      type_in editor, :enter
      assert_no_selector ".lexxy-prompt-menu--visible"
      click_on "Post"
    end

    assert_selector ".comment__body a.backlink-chip[href='#{project_note_path(@project, target_doc)}']", text: "Timber truss spec"
  end

  test "choosing an action while the filtered response arrives cancels the search cleanly" do
    sign_in @pat
    visit project_board_path(@project, boards(:alpha_board))
    find("[data-command-palette-open]").click
    assert_selector "#command_palette_results[complete] [role=option]", text: "New to-do"

    # Advance after the headers arrive, while Turbo still has to read the body.
    page.execute_script(<<~JS)
      const frame = document.querySelector("#command_palette_results")
      frame.addEventListener("turbo:before-fetch-response", () => {
        frame.querySelector("[href*='create=todo']").click()
      }, { once: true })
    JS
    fill_in "command-palette-q", with: "new to-do"
    assert_palette_step "New to-do · Choose a project"
    assert_empty browser_console_log.select { |entry| entry.message.include?("Uncaught") }
  end

  test "command palette quick-creates a card and a to-do and opens new doc and calendar" do
    other = Project.start(by: @pat, name: "Zeta Shed")
    other.pin!(by: @pat)
    sign_in @pat

    # On Alpha Build, New card puts Alpha Build first, lets you pick the board, and creates the card.
    visit project_path(@project)
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "New card"

    assert_palette_step "New card · Choose a project"
    options = all("dialog.command-palette [role=option]")
    assert_includes options.first.text, "Alpha Build"
    assert_includes options.first.text, "Current project"
    options.first.click

    assert_palette_step "New card · Alpha Build · Choose a board"
    find("dialog.command-palette [role=option]", text: "Build Board").click

    assert_palette_step "New card · Alpha Build · Build Board"
    fill_in "Card title", with: "Hang the front door"
    click_on "Add card"

    assert_text "Hang the front door"
    assert_current_path project_board_path(@project, boards(:alpha_board))

    # New to-do creates a to-do in the chosen project and list.
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "New to-do"
    assert_palette_step "New to-do · Choose a project"

    # The board can refresh behind the palette while a project is being picked.
    assert_selector "main turbo-cable-stream-source[connected]", visible: :all
    cards(:hang_doors).revise(by: members(:owner), title: "Hang the porch door")
    assert_selector ".card-tile", text: "Hang the porch door"
    assert_palette_step "New to-do · Choose a project", within: "dialog.command-palette[open]"
    find("dialog.command-palette [role=option]", text: "Alpha Build").click
    assert_palette_step "New to-do · Alpha Build · Choose a to-do list"
    find("dialog.command-palette [role=option]", text: "Punch list").click
    assert_palette_step "New to-do · Alpha Build · Punch list"
    fill_in "To-do", with: "Buy door hinges"
    click_on "Add to-do"
    assert_no_selector "dialog.command-palette[open]"
    visit project_todo_list_path(@project, todo_lists(:punch))
    assert_text "Buy door hinges"

    # New doc opens the new-doc form in the project's Docs & Files.
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "New doc"
    assert_palette_step "New doc · Choose a project"
    find("dialog.command-palette [role=option]", text: "Alpha Build").click
    assert_current_path new_project_note_path(@project)
    assert_selector "h1", text: "New doc"

    # Calendar is offered as a place in the palette.
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette[open]"
    choose_action "Calendar"
    assert_current_path calendar_path
  end

  %i[hover press].each do |gesture|
    test "Calendar stays under the pointer when matches arrive during a #{gesture}" do
      sign_in @pat
      visit new_project_note_path(@project)
      find("[data-command-palette-open]").click
      option = find("dialog.command-palette [href='#{calendar_path}']")
      # Hold the filtered request until the pointer reaches the original link.
      pause_palette_request
      fill_in "command-palette-q", with: "calendar"
      # Hovering can start a separate Turbo prefetch for Calendar.
      assert_selector "body[data-matches=waiting]"
      action = page.driver.browser.action.move_to(option.native, duration: 0)
      action.pointer_down(:left) if gesture == :press
      action.perform
      resume_palette_request
      if gesture == :press
        page.driver.browser.action.release.perform
      else
        page.driver.browser.action.click.perform
      end
      assert_current_path calendar_path
    end
  end

  test "Enter opens the match for the query just typed" do
    sign_in @pat
    find("[data-command-palette-open]").click
    assert_selector "dialog.command-palette [role=option]", text: "New card"
    find("#command-palette-q").send_keys("calendar", :enter)
    assert_current_path calendar_path
  end

  test "Enter follows the arrow selection even if the pending query drops it" do
    start_slow_search "calendar"
    field = find("#command-palette-q")
    field.send_keys(:arrow_down, :arrow_down)
    assert_selector "dialog [aria-selected=true]", text: "New doc"
    field.send_keys(:enter)
    page.execute_script("window.sendQuery()")
    assert_palette_step "New doc · Choose a project"
  end

  test "Enter follows the hovered option even if the pending query drops it" do
    start_slow_search "calendar"
    find("dialog [role=option]", text: "My notes").hover
    assert_selector "dialog [aria-selected=true]", text: "My notes"
    find("#command-palette-q").send_keys(:enter)
    assert_current_path personal_notes_path
  end

  test "Enter follows the hovered action instead of the first new match" do
    start_slow_search "new"
    find("dialog [role=option]", text: "New message").hover
    assert_selector "dialog [aria-selected=true]", text: "New message"
    find("#command-palette-q").send_keys(:enter)
    page.execute_script("window.sendQuery()")
    assert_palette_step "New message · Choose a project"
  end

  # An earlier search is cancelled when a later one starts, unless it began while
  # the matches before it were still being drawn. A slow computer draws slowly, so
  # there its late answer does arrive.
  test "a late answer to an earlier search does not replace the step or the newer matches" do
    sign_in @pat
    [ [ "New message", ".command-palette__step-title", "New message · Choose a project" ],
      [ nil, "[role=option][aria-selected=true]", "Calendar" ] ].product([ true, false ]).each do |(action, shown, text), drawing|
      visit root_path
      hold_drawing_once_suggestions_show if drawing
      find("[data-command-palette-open]").click
      assert_selector drawing ? "body[data-suggestions=held]" : "#command_palette_results[complete] [role=option]"
      pause_palette_request
      fill_in "command-palette-q", with: "new"
      assert_selector "body[data-matches=waiting]"
      page.execute_script("window.finishDrawing()") if drawing
      assert_selector "body[data-suggestions=drawn]" if drawing

      if action
        find("dialog [role=option]", text: action).hover
        assert_selector "dialog [aria-selected=true]", text: action
        find("#command-palette-q").send_keys(:enter)
      else
        fill_in "command-palette-q", with: "calendar"
      end
      assert_selector "dialog #{shown}", text: text
      assert_equal !drawing, page.evaluate_script("window.queryCancelled()"), "the earlier search was #{"not " if !drawing}cancelled"

      page.execute_script("window.sendQuery()")
      assert_selector "body[data-late=answered]" if drawing
      assert_selector "dialog #{shown}", text: text
      # An edit undone asks for the same matches again.
      find("#command-palette-q").send_keys("s", :backspace) unless action
      find("#command-palette-q").send_keys(:enter)
      assert_current_path action ? new_project_message_path(@project) : calendar_path
    end
  end

  test "every search is drawn and Enter acts on it, whatever is in it" do
    sign_in @pat
    visit project_path(@project)
    find("[data-command-palette-open]").click
    assert_selector "dialog [role=option]", text: "New card" # nothing typed yet
    [ "two words", "a & b=c", "#7 what? 100% %20 a+b", "Zoë 木 🪵", "'quoted' <b> \\" ].each do |search|
      fill_in "command-palette-q", with: search
      assert_selector "dialog [role=option]", text: "Search everything for “#{search}”"
    end
    fill_in "command-palette-q", with: ""
    assert_no_selector "dialog [role=option]", text: "Search everything"
    assert_selector "dialog [role=option][aria-selected=true]", text: "New card"
    fill_in "command-palette-q", with: "no match & none"
    find("#command-palette-q").send_keys(:enter)
    assert_current_path search_path(q: "no match & none")
  end

  # The address in an answer is as the server received it.
  test "an answer counts however a proxy wrote its address, but not when it is to another question" do
    sign_in @pat
    {
      "as it was sent" => "query",
      "%20 for a space" => "query.replaceAll('+', '%20')",
      "small letters in codes" => "query.replace(/%../g, (code) => code.toLowerCase())",
      "letters not coded" => "query.replace('%C3%AB', 'ë')",
      "an & at the end" => "query + '&'",
      "another order" => "query.split('&').reverse().join('&')"
    }.each do |how, rewritten|
      visit project_path(@project)
      find("[data-command-palette-open]").click
      assert_selector "dialog [role=option]", text: "New card"
      rewrite_answers rewritten
      fill_in "command-palette-q", with: "Zoë & no one"
      assert_selector "dialog [role=option]", text: "Search everything for “Zoë & no one”"
      assert_selector "body[data-rewritten]" unless how == "as it was sent"
      find("#command-palette-q").send_keys(:enter)
      assert_current_path search_path(q: "Zoë & no one")
    end

    { "another word" => "query.replace('Zo', 'Jo')", "another step" => "query + '&create=card'", "nothing typed" => "query.replace(/&?q=[^&]*/, '')" }.each do |how, rewritten|
      visit project_path(@project)
      find("[data-command-palette-open]").click
      assert_selector "dialog [role=option]", text: "New card"
      rewrite_answers rewritten
      page.execute_script(<<~JS)
        document.querySelector("#command_palette_results").addEventListener("turbo:frame-render", () => document.body.dataset.late = "answered")
      JS
      fill_in "command-palette-q", with: "Zoë & no one"
      assert_selector "body[data-rewritten][data-late=answered]"
      assert_no_selector "dialog [role=option]", text: "Search everything", wait: 0
    end
  end

  test "a second Enter while choosing New doc does not choose a project" do
    sign_in @pat
    find("[data-command-palette-open]").click
    assert_selector "dialog [role=option]", text: "New doc"
    pause_palette_request
    find("#command-palette-q").send_keys(:arrow_down, :arrow_down, :enter, :enter)
    resume_palette_request
    assert_palette_step "New doc · Choose a project", within: "dialog[open]"
  end

  test "Enter before the initial suggestions arrive does not start New card" do
    sign_in @pat
    pause_palette_request
    find("body").send_keys([ :control, "k" ])
    find("#command-palette-q").send_keys(:enter)
    resume_palette_request
    assert_selector "dialog [role=option][aria-selected=true]", text: "New card"
    assert_no_selector "dialog .command-palette__step-title"
  end

  test "reopening the palette includes a bookmark added since the last visit" do
    sign_in @pat
    visit project_card_path(@project, cards(:frame_walls))
    find("[data-command-palette-open]").click
    assert_selector "dialog [role=option]", text: "New card"
    find("#command-palette-q").send_keys(:escape)
    click_on "Bookmark this card"
    assert_button "Remove bookmark"
    find("[data-command-palette-open]").click
    assert_selector "dialog [aria-label=Bookmarks] [role=option]", text: "Frame the walls"
  end

  test "a click still follows a hovered link when the incoming list omits it" do
    start_slow_search "calendar"
    find("dialog [role=option]", text: "My notes").hover
    resume_palette_request
    page.driver.browser.action.click.perform
    assert_current_path personal_notes_path
  end

  test "Enter falls back to full search when the typed query fails" do
    sign_in @pat
    find("[data-command-palette-open]").click
    assert_selector "dialog [role=option]", text: "New card"
    fail_next_query
    find("#command-palette-q").send_keys("calendar", :enter)
    assert_current_path search_path(q: "calendar")
  end

  test "a failed link prefetch leaves Enter waiting for the palette query" do
    sign_in @pat
    find("[data-command-palette-open]").click
    notes = find("dialog [role=option]", text: "My notes")
    page.execute_script(<<~JS, notes)
      // Cairn disables hover prefetching globally; enable it locally to test the frame's bubbling guard.
      document.querySelector("meta[name='turbo-prefetch']")?.remove()
      const link = arguments[0]
      link.addEventListener("turbo:before-fetch-request", event => {
        event.detail.fetchRequest = { response: new Promise(resolve => {
          window.failPrefetch = () => resolve(new Response("", { status: 500 }))
        }) }
        document.body.dataset.prefetch = "waiting"
      }, { once: true })
      link.addEventListener("turbo:before-fetch-response", () => document.body.dataset.prefetch = "failed", { once: true })
    JS
    notes.hover
    assert_selector "body[data-prefetch=waiting]"
    pause_palette_request
    find("#command-palette-q").send_keys("calendar", :enter)
    assert_selector "body[data-matches=waiting]"
    page.execute_script("window.failPrefetch()")
    assert_selector "body[data-prefetch=failed]"
    page.execute_script("window.sendQuery()")
    assert_current_path calendar_path
  end

  test "Enter during frame replacement follows the chosen action" do
    start_slow_search "new"
    find("#command-palette-q").send_keys(:arrow_down)
    assert_selector "dialog [aria-selected=true]", text: "New to-do"
    # Press Enter after the new HTML lands but before turbo:frame-load.
    page.execute_script(<<~JS)
      const frame = document.querySelector("#command_palette_results")
      new MutationObserver((changes, observer) => {
        if (!frame.querySelector("[role=listbox]")) return
        observer.disconnect()
        document.querySelector("#command-palette-q").dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }))
      }).observe(frame, { childList: true })
      window.sendQuery()
    JS
    assert_palette_step "New to-do · Choose a project"
  end

  test "a failed project filter stays in quick create and Enter retries" do
    sign_in @pat
    find("[data-command-palette-open]").click
    find("dialog [role=option]", text: "New card").click
    assert_palette_step "New card · Choose a project"
    pause_palette_request
    fail_next_query
    field = find("#command-palette-q")
    field.send_keys("alpha", :enter)
    assert_selector "body[data-matches=waiting]"
    page.execute_script("window.sendQuery()")
    assert_palette_step "Choose a project", within: "body[data-query=failed] dialog[open]"
    assert_field "command-palette-q", with: "alpha"
    field.send_keys(:enter)
    assert_palette_step "New card · Alpha Build · Choose a board"
  end

  test "typing after an arrow clears the old highlight and Enter follows the new query" do
    sign_in @pat
    find("[data-command-palette-open]").click
    assert_selector "dialog [role=option]", text: "New card"
    field = find("#command-palette-q")
    field.send_keys(:arrow_down)
    assert_selector "dialog [aria-selected=true]", text: "New to-do"
    pause_palette_request
    field.send_keys("calendar")
    assert_selector "body[data-matches=waiting]"
    assert_no_selector "dialog [aria-selected=true]", wait: 0
    assert_nil field["aria-activedescendant"]
    field.send_keys(:enter)
    page.execute_script("window.sendQuery()")
    assert_current_path calendar_path
  end

  test "Enter after undoing an edit waits for the same query to refresh" do
    sign_in @pat
    find("[data-command-palette-open]").click
    field = find("#command-palette-q")
    field.send_keys("calendar")
    assert_selector "dialog [aria-selected=true]", text: "Calendar"
    pause_palette_request
    field.send_keys("s", :backspace, :enter)
    assert_selector "body[data-matches=waiting]"
    page.execute_script("window.sendQuery()")
    assert_current_path calendar_path
  end

  test "holding Enter on New doc does not choose the first project" do
    sign_in @pat
    find("[data-command-palette-open]").click
    assert_selector "dialog [role=option]", text: "New doc"
    field = find("#command-palette-q")
    field.send_keys(:arrow_down, :arrow_down, :enter)
    assert_palette_step "New doc · Choose a project"
    page.execute_script(<<~JS, field)
      arguments[0].dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", repeat: true, bubbles: true, cancelable: true }))
    JS
    assert_palette_step "New doc · Choose a project", within: "dialog[open]"
  end

  private
    # The palette shows this step. If it does not, says what it did show, and
    # what the browser logged, so that a failure on CI explains itself.
    def assert_palette_step(title, within: "dialog")
      assert_selector "#{within} .command-palette__step-title", text: title
    rescue Minitest::Assertion, Capybara::ExpectationNotMet => error
      flunk "#{error.message}\n#{palette_state}\nbrowser log:\n#{browser_console_log.map { |entry| "  #{entry.level}: #{entry.message}" }.join("\n")}"
    end

    def palette_state
      page.evaluate_script(<<~JS)
        (() => {
          const field = document.querySelector("#command-palette-q")
          const frame = document.querySelector("#command_palette_results")
          const has = document.activeElement
          if (!field || !frame) return `no palette on ${location.href}`
          const options = [ ...frame.querySelectorAll("[role=option]") ].map(option =>
            `  ${option.id === field.getAttribute("aria-activedescendant") ? "active" : "      "} ` +
            `${option.getAttribute("aria-selected") === "true" ? "selected" : "        "} ` +
            option.textContent.trim().replace(/\\s+/g, " "))
          return [
            `palette: ${field.closest("dialog").open ? "open" : "closed"}`,
            `step: ${frame.querySelector(".command-palette__step-title")?.textContent ?? "none"}`,
            `field: ${JSON.stringify(field.value)}, named ${JSON.stringify(field.getAttribute("aria-label"))}`,
            `asked for: ${frame.getAttribute("src")}${frame.hasAttribute("busy") ? " (still loading)" : ""}`,
            `list is for: ${frame.querySelector("[role=listbox]")?.dataset.resultsFor ?? "no list"}`,
            `focus: ${has.tagName.toLowerCase()}${has.id && "#" + has.id}, page has it: ${document.hasFocus()}`,
            `notes of the test: ${JSON.stringify(document.body.dataset)}`,
            `options (${options.length}):`, ...options
          ].join("\\n")
        })()
      JS
    end

    # Answers the palette as if something had written the query differently on its way to the server.
    def rewrite_answers(rewritten)
      page.execute_script(<<~JS)
        const rewrite = (query) => #{rewritten}
        const real = window.fetch
        window.fetch = async (...request) => {
          const response = await real(...request)
          if (new URL(response.url).pathname !== "/jump") return response
          const page = new DOMParser().parseFromString(await response.text(), "text/html")
          for (const [ name, key ] of [ [ "data-answers", "answers" ], [ "data-results-for", "resultsFor" ] ]) {
            for (const element of page.querySelectorAll(`[${name}]`)) {
              const [ path, query ] = element.dataset[key].split("?")
              if (rewrite(query) !== query) document.body.dataset.rewritten = "true"
              element.dataset[key] = `${path}?${rewrite(query)}`
            }
          }
          const answer = new Response(page.documentElement.outerHTML, response)
          return Object.defineProperty(answer, "url", { value: response.url })
        }
      JS
    end

    def fail_next_query
      page.execute_script(<<~JS)
        const frame = document.querySelector("#command_palette_results")
        frame.addEventListener("turbo:before-fetch-request", event => {
          event.detail.fetchRequest = { response: Promise.resolve(new Response("", { status: 503 })) }
        }, { once: true })
        frame.addEventListener("turbo:before-fetch-response", () => document.body.dataset.query = "failed", { once: true })
      JS
    end

    def start_slow_search(query)
      sign_in @pat
      find("[data-command-palette-open]").click
      assert_selector "dialog [role=option]", text: "New card"
      pause_palette_request
      fill_in "command-palette-q", with: query
      assert_selector "body[data-matches=waiting]"
    end

    # The first matches are on the page, but loading them has not
    # finished: that takes the browser drawing a few more times.
    def hold_drawing_once_suggestions_show
      page.execute_script(<<~JS)
        const frame = document.querySelector("#command_palette_results")
        const draw = window.requestAnimationFrame.bind(window)
        let held = null
        window.requestAnimationFrame = done => held ? held.push(done) : draw(done)
        new MutationObserver((changes, observer) => {
          if (!frame.querySelector("[role=option]")) return
          observer.disconnect()
          held = []
          document.body.dataset.suggestions = "held"
        }).observe(frame, { childList: true })
        window.finishDrawing = () => {
          frame.addEventListener("turbo:frame-load", () => document.body.dataset.suggestions = "drawn", { once: true })
          const waiting = held
          held = null
          waiting.forEach(draw)
        }
        frame.addEventListener("turbo:frame-render", ({ detail }) => {
          if (detail.fetchResponse.response.url.endsWith("q=new")) document.body.dataset.late = "answered"
        })
      JS
    end

    def pause_palette_request
      page.execute_script(<<~JS)
        const frame = document.querySelector("#command_palette_results")
        const ready = () => document.body.dataset.matches = "ready"
        frame.addEventListener("turbo:before-frame-render", event => {
          if (event.defaultPrevented) ready()
          else frame.addEventListener("turbo:frame-load", ready, { once: true })
        }, { once: true })
        frame.addEventListener("turbo:before-fetch-request", event => {
          event.preventDefault()
          window.sendQuery = event.detail.resume
          window.queryCancelled = () => event.detail.fetchOptions.signal.aborted
          document.body.dataset.matches = "waiting"
        }, { once: true })
      JS
    end

    def resume_palette_request
      assert_selector "body[data-matches=waiting]"
      page.execute_script("window.sendQuery()")
      assert_selector "body[data-matches=ready]"
    end

    def choose_action(title)
      query = title.downcase
      fill_in "command-palette-q", with: query
      # All four actions are also in the unfiltered suggestions.
      assert_selector "dialog.command-palette [role=option]", text: "Search everything for “#{query}”"
      find("dialog.command-palette [role=option]", text: title).click
    end
end
