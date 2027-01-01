require "test_helper"

# A browser shows a page it stored again on Back without asking the server, so
# a page made for someone is sent to be stored nowhere. What is not a page, or
# is the same for everyone, is stored as before.
class SignedInPagesNotStoredTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:alpha)
    @card = cards(:frame_walls)
  end

  test "every kind of signed-in page is stored nowhere" do
    sign_in_as members(:person)
    pages = [ root_path, project_path(@project), project_board_path(@project, boards(:alpha_board)), project_card_path(@project, @card),
      project_todo_list_path(@project, todo_lists(:punch)), project_check_in_path(@project, check_ins(:weekly_alpha)), inbox_path, profile_path ]
    pages.each { |path| assert_stored_nowhere(path) }
    assert_stored_nowhere project_card_path(@project, @card), headers: { "Turbo-Frame" => "card_drawer" }

    get members_path # only the owner's: the page that says no
    assert_response :forbidden
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "a page says for whom it is only to that member, and only when it is stored nowhere" do
    person, owner = members(:person), members(:owner)
    _, token = ShareLink.issue!(shareable: @card, by: person)
    says = -> { response.headers["X-Signed-In"] }

    [ new_session_path, share_path(token: token), join_path(invitations(:open).token) ].each { |path| get path; assert_nil says.call, path }
    get project_card_path(@project, @card)
    assert_redirected_to new_session_path
    assert_nil says.call

    [ person, owner ].each do |member|
      post session_path, params: { email_address: member.email_address, password: "password123" }
      assert_response :redirect
      assert_nil says.call
      get projects_path
      assert_equal [ member.id.to_s, "no-store" ], [ says.call, response.headers["Cache-Control"] ]

      get share_path(token: token) # the same for everyone
      assert_equal [ nil, "private, no-store" ], [ says.call, response.headers["Cache-Control"] ]

      delete session_path
      assert_redirected_to new_session_path
      assert_nil says.call
    end
  end

  test "sign in, a picture and the app's own files are stored as before" do
    get new_session_path
    assert_equal "max-age=0, private, must-revalidate", response.headers["Cache-Control"]

    person = members(:person)
    person.avatar.attach(io: file_fixture("photo.png").open, filename: "photo.png", content_type: "image/png")
    sign_in_as person
    get member_avatar_path(person, v: person.avatar.blob.id)
    assert_response :success
    assert_equal "max-age=31556952, private", response.headers["Cache-Control"]

    get ActionController::Base.helpers.asset_path("application.js")
    assert_response :success
    assert_no_match(/no-store/, response.headers["Cache-Control"].to_s)
  end

  private
    def assert_stored_nowhere(path, **options)
      get(path, **options)
      assert_response :success, path
      assert_equal "no-store", response.headers["Cache-Control"], path
    end
end
