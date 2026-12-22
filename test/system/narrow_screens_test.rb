require "application_system_test_case"

# Every page fits a 360-pixel phone without scrolling sideways, with the
# composer on it and with long unbroken words in every name and text, and the
# project's home fits a wide screen too. A board pans its own columns, so its
# page is checked for the page, not the columns.
class NarrowScreensTest < ApplicationSystemTestCase
  WORD = "Supercalifragilisticexpialidocious" * 3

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

  test "pages with long unbroken words fit a phone" do
    long_words_everywhere
    page.current_window.resize_to(360, 740)
    sign_in @pat
    [ project_card_path(@project, @card), project_todo_path(@project, @todo), project_message_path(@project, @message),
      project_note_path(@project, @note), projects_path, root_path, overview_path, assignments_path, mentions_path,
      activity_path, project_path(@project), project_activity_path(@project), project_people_path(@project),
      project_todo_lists_path(@project), project_todo_list_path(@project, @list), project_messages_path(@project),
      project_notes_path(@project), project_boards_path(@project), project_board_path(@project, boards(:alpha_board)),
      search_path(q: "Supercalifragilisticexpialidocious"), profile_path, agents_path ].each { |path| assert_fits path }
  end

  test "the members page fits a phone with a long name and address" do
    long_words_everywhere
    page.current_window.resize_to(360, 740)
    sign_in members(:owner)
    assert_fits members_path
  end

  test "the project's home and the activity fit a wide screen with long words" do
    long_words_everywhere
    page.current_window.resize_to(1440, 900)
    sign_in @pat
    assert_fits project_path(@project)
    assert_fits activity_path
  end

  private
    def long_words_everywhere
      members(:teammate).update_columns(name: "Sam #{WORD}", email_address: "#{WORD.downcase}@example.com")
      @project.update_columns(name: "Alpha #{WORD}")
      @list.update_columns(name: "List #{WORD}")
      @card.revise(by: @pat, title: "Card #{WORD}", description: "<p>#{WORD}#{WORD}</p>", assignee_ids: [ @pat.id ])
      @card.add_step(by: @pat, title: "Step #{WORD}").complete!(by: @pat)
      @card.comment(by: @pat, body: "<p>#{WORD}#{WORD}</p>")
      @todo.revise(by: @pat, title: "To-do #{WORD}", notes: "<p>#{WORD}</p>", assignee_ids: [ @pat.id ])
      @todo.complete!(by: @pat)
      [ @message, @note, messages(:pats_draft) ].each { |writing| writing.update_columns(title: "#{writing.title} #{WORD}") }
      @message.comment(by: @pat, body: "<p>#{WORD}</p>")
    end

    # The page scrolls no wider than the window; on failure, names the elements
    # that stick out past its right edge. The composer folds its toolbar a frame
    # after it is drawn, which a busy machine can take its time over.
    def assert_fits(path)
      visit path
      assert_selector "body"
      widths = nil
      give_up = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
      loop do
        widths = page.evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
        return assert_operator(widths[0], :<=, widths[1]) if widths[0] <= widths[1]
        break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > give_up
        sleep 0.05
      end

      culprits = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("body *"))
          .filter(e => e.getBoundingClientRect().right > window.innerWidth + 1 && !e.closest(".board__columns"))
          .slice(-6).map(e => e.tagName + "." + e.className + " → " + Math.round(e.getBoundingClientRect().right))
      JS
      flunk "#{path} is #{widths[0]} wide in a #{widths[1]} window: #{culprits.join(", ")}"
    end
end
