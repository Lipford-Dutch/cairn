require "application_system_test_case"

# Every page fits a 360-pixel phone without scrolling sideways, with the
# composer on it. A board pans its own columns, so its page is checked for
# the page, not the columns.
class NarrowScreensTest < ApplicationSystemTestCase
  setup do
    @pat, @project = members(:person), projects(:alpha)
    @card, @todo, @list = cards(:frame_walls), todos(:nails), todo_lists(:punch)
    @message, @note = messages(:kickoff), notes(:spec)
  end

  test "pages with the composer fit a phone" do
    page.current_window.resize_to(360, 740)
    sign_in @pat
    [ project_card_path(@project, @card), edit_project_card_path(@project, @card),
      project_todo_path(@project, @todo), edit_project_todo_path(@project, @todo),
      project_message_path(@project, @message), edit_project_message_path(@project, @message),
      project_message_path(@project, messages(:pats_draft)), new_project_message_path(@project),
      project_note_path(@project, @note), edit_project_note_path(@project, @note), new_project_note_path(@project) ]
      .each { |path| assert_fits path }
  end

  private
    # The page scrolls no wider than the window; on failure, names the elements
    # that stick out past its right edge.
    def assert_fits(path)
      visit path
      assert_selector "body"
      widths = page.evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
      return assert_operator(widths[0], :<=, widths[1]) if widths[0] <= widths[1]

      culprits = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("body *"))
          .filter(e => e.getBoundingClientRect().right > window.innerWidth + 1 && !e.closest(".board__columns"))
          .slice(-6).map(e => e.tagName + "." + e.className + " → " + Math.round(e.getBoundingClientRect().right))
      JS
      flunk "#{path} is #{widths[0]} wide in a #{widths[1]} window: #{culprits.join(", ")}"
    end
end
