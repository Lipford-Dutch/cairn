require "application_system_test_case"

class CardDependenciesTest < ApplicationSystemTestCase
  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
    @walls = cards(:frame_walls)
    @doors = cards(:hang_doors)
  end

  test "pick a blocker by typing, see Blocked on the board and table, and finishing the blocker clears it" do
    sign_in @pat

    # Invisible on a card with none, but for the picker.
    visit project_card_path(@project, @doors)
    assert_no_selector "#card-blocking"
    assert_no_selector ".blocked-note"

    within("#card-blocked-by") do
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "fram"
      click_on "Frame the walls"
    end
    within("#card-blocked-by") do
      assert_link "Frame the walls"
      assert_selector ".blocked-note", text: "Blocked"
    end
    assert_equal [ @walls ], @doors.reload.blockers.to_a

    # Its mirror on the blocker.
    click_on "Frame the walls"
    within("#card-blocking") { assert_link "Hang the doors" }

    # The quiet mark on the tile and in Table view.
    visit project_board_path(@project, @board)
    within("#card_#{@doors.id}") { assert_selector ".blocked-note", text: "Blocked" }
    within("#card_#{@walls.id}") { assert_no_selector ".blocked-note" }
    visit project_board_path(@project, @board, view: "table")
    within("#row_card_#{@doors.id}") { assert_selector ".blocked-note", text: "Blocked" }

    # Finishing the blocker clears it.
    visit project_card_path(@project, @walls)
    select "Done", from: "Column"
    assert_select "Column", selected: "Done"
    visit project_board_path(@project, @board)
    assert_selector "#card_#{@doors.id}"
    within("#card_#{@doors.id}") { assert_no_selector ".blocked-note" }
    visit project_card_path(@project, @doors)
    within("#card-blocked-by") do
      assert_no_selector ".blocked-note"
      assert_text "Finished"
    end
  end

  test "in the drawer: add a blocker by search, then remove it" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"

    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
      assert_selector "h1", text: "Hang the doors"
    end
    # The board behind shows the mark while the drawer is open.
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }

    within("#card-drawer") do
      find("button[aria-label='Remove Pour the footing from blocked by']").click
      assert_no_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_no_selector ".blocked-note" }
    assert_empty @doors.reload.blockers
  end

  test "the board shows a save whose form left the drawer before it was done" do
    sign_in @pat
    visit project_board_path(@project, @board)
    page.execute_script(<<~JS)
      document.addEventListener("turbo:submit-start", (event) => {
        if (event.target.method === "post") setTimeout(() => event.target.remove())
      })
      const fetchNow = window.fetch
      window.fetch = async (input, options) => {
        if (/post/i.test(options?.method)) await new Promise((done) => setTimeout(done, 300))
        return fetchNow(input, options)
      }
    JS
    click_on "Hang the doors"
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }
    assert_no_selector ".flash", text: "Blocked by", visible: :all
  end

  test "the live refresh a save causes does not swallow one asked for just before it" do
    sign_in @pat
    visit project_board_path(@project, @board)
    # Both come within Turbo's debounce, the page's own last.
    page.execute_script(<<~JS)
      document.addEventListener("turbo:submit-end", (event) => {
        const own = Array.from(window.Turbo.session.recentRequests).at(-1)
        if (event.target.method === "post") setTimeout(() => window.Turbo.renderStreamMessage(`<turbo-stream action="refresh" request-id="${own}"></turbo-stream>`), 50)
      })
    JS
    click_on "Hang the doors"
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "pour"
      click_on "Pour the footing"
      assert_selector "#card-blocked-by a", text: "Pour the footing"
    end
    within("#card_#{@doors.id}") { assert_selector ".blocked-note" }
  end

  test "the board shows a save that a search in the drawer cut off" do
    open_drawer_with_slow_saves(answer_after: 500)
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      select "High", from: "Priority"
      fill_in "Find a card in this project", with: "pour"
    end
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "the board shows a save that a quicker one cut off before the server had it" do
    open_drawer_with_slow_saves(send_after: 1500, only_first: true)
    within("#card-drawer") do
      select "High", from: "Priority"
      select "Done", from: "Column"
    end
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
    assert_selector "#column_#{columns(:alpha_done).id} #card_#{@doors.id}"
  end

  test "the board shows a save made while it was being refreshed, with the drawer closed meanwhile" do
    open_drawer_with_slow_saves
    page.execute_script(<<~JS)
      const send = window.fetch
      window.fetch = async (input, options) => {
        const answer = await send(input, options)
        if (new URL(input.url || input, location.href).pathname === location.pathname) await new Promise((done) => setTimeout(done, 1500))
        return answer
      }
      window.Turbo.session.refresh(document.baseURI)
      document.addEventListener("turbo:submit-end", () => document.querySelector("[data-action*='card-drawer#close']").click(), { once: true })
    JS
    sleep 0.4 # Turbo starts it after 150 ms
    within("#card-drawer") { select "High", from: "Priority" }
    assert_no_selector "#card-drawer"
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "a save cut off as the connection drops keeps the page, and the board catches up once back online" do
    open_drawer_with_slow_saves(send_after: 1500, only_first: true)
    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "onLine", { configurable: true, get: () => window.connected ?? true })
      window.refreshes = 0
      document.addEventListener("turbo:visit", () => window.refreshes++)
    JS
    within("#card-drawer") do
      find("#card-blocked-by summary", text: "+ Blocked by").click
      select "High", from: "Priority"
      page.execute_script("window.connected = false")
      fill_in "Find a card in this project", with: "pour"
    end
    sleep 2
    assert_equal 0, page.evaluate_script("window.refreshes")
    page.execute_script("window.connected = true; window.dispatchEvent(new Event('online'))")
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "a card opens in the drawer again after pointing at Open full page" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    within("#card-drawer") { find("a", text: "Open full page").hover }
    sleep 0.5 # longer than Turbo waits before it fetches a link ahead
    page.execute_script("document.querySelector('#card-drawer [data-action*=\"card-drawer#close\"]').click()")
    assert_no_selector "#card-drawer"
    page.execute_script("document.querySelector('#card_#{@doors.id} a').click()")
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
  end

  test "Back comes back to the board after a card was opened in the drawer" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Hang the doors"
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    find("#card-drawer").send_keys(:escape)
    assert_no_selector "#card-drawer"
    within(".breadcrumb") { click_on @project.name }
    assert_selector ".page-heading h1", text: @project.name
    page.go_back
    assert_selector "h1", text: @board.name
    assert_selector "#card_#{@doors.id}"

    click_on "Hang the doors"
    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      click_on "Open full page"
    end
    assert_current_path project_card_path(@project, @doors)
    page.go_back
    within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    assert_selector "#card_#{@doors.id}"
    page.go_back
    assert_no_selector "#card-drawer"
    assert_selector "h1", text: @board.name
    page.go_forward
    within("#card-drawer") do
      assert_selector "h1", text: "Hang the doors"
      select "High", from: "Priority"
    end
    within("#card_#{@doors.id}") { assert_selector ".priority-meta", text: "High" }
  end

  test "the search offers no card that would close a loop, and the move form warns about links" do
    @doors.add_blocker(@walls, by: @pat)
    sign_in @pat
    visit project_card_path(@project, @walls)

    within("#card-blocked-by") do
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "hang"
      assert_text "No card matches."
    end

    visit new_project_card_transfer_path(@project, @doors)
    assert_selector "#transfer-dependencies-note", text: "no longer blocked by or blocking"
  end

  test "trashing and restoring a blocker on another board changes the Blocked mark on this one" do
    far = Board.start(project: @project, by: @pat, name: "Second").columns.first.add_card(by: @pat, title: "Order the hinges")
    @doors.add_blocker(far, by: @pat)
    sign_in @pat
    visit project_board_path(@project, @board)
    assert_selector "#card_#{@doors.id} .blocked-note"
    assert_selector "turbo-cable-stream-source[connected]", visible: :all

    far.trash!(by: @pat)
    assert_no_selector "#card_#{@doors.id} .blocked-note", wait: 10
    far.restore_from_trash!(by: @pat)
    assert_selector "#card_#{@doors.id} .blocked-note", wait: 10
  end

  test "a client sees a blocking card shown to them, without controls, and nothing of the others" do
    client = Member.create!(kind: "person", name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    @project.memberships.create!(member: client, role: "client")
    [ @doors, @walls ].each { |card| card.update!(visible_to_clients: true) }
    @doors.add_blocker(@walls, by: @pat)
    @walls.add_blocker(cards(:pour_footing), by: @pat)

    sign_in client
    visit project_card_path(@project, @doors)
    within("#card-blocked-by") do
      assert_selector ".blocked-note", text: "Blocked"
      assert_no_text "+ Blocked by"
      click_on "Frame the walls"
    end
    within("#card-blocking") { assert_link "Hang the doors" }
    assert_no_selector "#card-blocked-by"
    assert_no_text "Pour the footing"
  end

  private
    # Saves reach the server send_after ms late and answer answer_after ms late,
    # and one the page gives up on is saved all the same, as on a slow network.
    def open_drawer_with_slow_saves(send_after: 0, answer_after: 0, only_first: false)
      sign_in @pat
      visit project_board_path(@project, @board)
      page.execute_script(<<~JS)
        const fetchNow = window.fetch
        const wait = (ms) => new Promise((done) => setTimeout(done, ms))
        let saves = 0
        window.fetch = (input, options) => {
          if (!/post|patch/i.test(options?.method) || (#{only_first} && saves++)) return fetchNow(input, options)
          return new Promise((answer, fail) => {
            options.signal?.addEventListener("abort", () => fail(new DOMException("Cut off", "AbortError")))
            wait(#{send_after}).then(() => fetchNow(input, { ...options, signal: undefined }))
              .then(async (response) => { await wait(#{answer_after}); answer(response) })
          })
        }
      JS
      click_on "Hang the doors"
      within("#card-drawer") { assert_selector "h1", text: "Hang the doors" }
    end
end
