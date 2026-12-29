require "test_helper"

# What a client sees and what the team is offered, through the web
# (2026-12-21 review, B8, B9, B22, B32, D15, and the flat-team confirmations).
class ClientAccountsPagesTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @alpha = projects(:alpha)
    @card = cards(:frame_walls).tap { |card| card.update!(visible_to_clients: true) }
    @clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    @alpha.memberships.create!(member: @clara, role: "client")
  end

  test "a card export lists only the dependencies its reader can see" do
    pat = members(:person)
    doors = cards(:hang_doors)
    @card.add_blocker(cards(:pour_footing), by: pat)
    doors.add_blocker(@card, by: pat)
    doors.update!(visible_to_clients: true)
    path = project_markdown_export_path(@alpha, "cards", @card, format: :md)

    sign_in_as @clara
    get path
    assert_includes response.body, "- Blocking: Hang the doors"
    assert_not_includes response.body, "Pour the footing"
    assert_not_includes response.body, "Blocked by"

    sign_in_as pat
    get path
    assert_includes response.body, "- Blocked by: Pour the footing"
    assert_includes response.body, "- Blocking: Hang the doors"
    cards(:pour_footing).trash!(by: pat)
    get path
    assert_not_includes response.body, "Pour the footing"
  end

  test "a client sees nothing of a vote, and the vote routes are not found for them" do
    vote = @card.start_vote(by: members(:person), quorum: 2)
    vote.cast_ballot(by: members(:person), choice: "block", note: "client has not paid the deposit")
    messages(:kickoff).update!(visible_to_clients: true)
    messages(:kickoff).start_vote(by: members(:person))

    sign_in_as @clara
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".vote-panel", count: 0
    assert_no_match "client has not paid the deposit", response.body
    assert_no_match "Decision vote", response.body

    get project_message_path(@alpha, messages(:kickoff))
    assert_response :success
    assert_select ".vote-panel", count: 0

    patch project_card_vote_path(@alpha, @card)
    assert_response :not_found
    assert_not vote.reload.closed?

    sign_in_as members(:person)
    get project_card_path(@alpha, @card)
    assert_select ".vote-panel", text: /client has not paid the deposit/
  end

  test "a client exports what is shown to them, and nothing else" do
    sign_in_as @clara
    get project_markdown_export_path(@alpha, "cards", @card, format: :md)
    assert_response :success
    assert_match "# Frame the walls", response.body

    get project_markdown_export_path(@alpha, "cards", cards(:hang_doors), format: :md)
    assert_response :not_found
    get project_markdown_export_path(@alpha, "messages", messages(:rules), format: :md)
    assert_response :not_found
  end

  test "a client-only account's dock holds Projects alone and no agents or tokens are offered" do
    sign_in_as @clara
    get projects_path
    assert_select ".dock__nav a.dock__place", count: 1
    assert_select ".dock__nav a.dock__place", text: "Projects"
    assert_select "#account-menu a[href='#{mentions_path}']", count: 0
    assert_select "#account-menu a[href='#{agents_path}']", count: 0

    get profile_path
    assert_response :success
    assert_select "#agent-form, #access-token-form, #connector-token-form", count: 0
    get agents_path
    assert_response :forbidden
    assert_not CommandPalette.new(@clara, "agents").items.any? { |item| item.title == "Agents" }

    sign_in_as members(:person)
    get projects_path
    assert_select ".dock__nav a.dock__place", count: 6
    assert_select ".dock__nav a[href='#{agents_path}']", text: "Agents"
    get agents_path
    assert_response :success
  end

  test "the owner's add list marks a client elsewhere and chooses Client for them" do
    beta = projects(:beta)
    sign_in_as members(:owner)
    get project_people_path(beta)
    assert_select "select[name='membership[member_id]'] option[value='#{@clara.id}'][data-role='client']", text: "Clara Client (client elsewhere)"
    assert_select "select[name='membership[member_id]'] option[value='#{members(:person).id}'][data-role='member']", text: "Pat Person"
  end

  test "a team member does not see another project's client, and a hand-made add finds no one" do
    beta = projects(:beta)
    @alpha.memberships.find_by(member: @clara).destroy!
    beta.memberships.create!(member: @clara, role: "client")
    pat = members(:person)
    sign_in_as pat
    get project_people_path(@alpha)
    assert_select "select[name='membership[member_id]'] option", text: /Clara Client/, count: 0

    %w[ member client ].each do |role|
      post project_memberships_path(@alpha), params: { membership: { member_id: @clara.id, role: role } }
      assert_response :not_found, role
      # Not found, as for anyone else: no flash names her (the debug page in
      # tests quotes source, so the body itself is not checked).
      assert_nil flash[:alert]
      assert_nil flash[:notice]
    end
    assert_not @alpha.memberships.exists?(member: @clara)
  end

  test "a team member who shares a project with a client may add them only as a client" do
    gamma = Project.create!(name: "Gamma", created_by: members(:person))
    gamma.memberships.create!(member: members(:person))
    sign_in_as members(:person)

    post project_memberships_path(gamma), params: { membership: { member_id: @clara.id, role: "member" } }
    assert_redirected_to project_people_path(gamma)
    follow_redirect!
    assert_select ".flash", text: /Clara Client is a client elsewhere; only the owner of Cairn can put them on a team/
    assert_not gamma.memberships.exists?(member: @clara)

    post project_memberships_path(gamma), params: { membership: { member_id: @clara.id, role: "client" } }
    assert gamma.memberships.find_by(member: @clara).client?
  end

  test "removing someone from a project and making them a client both ask first" do
    sign_in_as members(:person)
    get project_people_path(@alpha)
    sam = memberships(:sam_on_alpha)
    assert_select "form[action='#{project_membership_path(@alpha, sam)}'][data-turbo-confirm='Remove Sam Teammate from Alpha Build? Their agents leave with them.']"
    assert_select "form[action='#{project_membership_role_path(@alpha, sam)}'][data-turbo-confirm]"
    pat = memberships(:pat_on_alpha)
    assert_select "form[action='#{project_membership_path(@alpha, pat)}'][data-turbo-confirm^='Leave Alpha Build?']"
  end

  test "a team member is not offered Move to the team for a client-only account" do
    clara_on_alpha = @alpha.memberships.find_by(member: @clara)
    sign_in_as members(:person)
    get project_people_path(@alpha)
    assert_select "form[action='#{project_membership_role_path(@alpha, clara_on_alpha)}']", count: 0

    sign_in_as members(:owner)
    get project_people_path(@alpha)
    assert_select "form[action='#{project_membership_role_path(@alpha, clara_on_alpha)}']", text: /Move to the team/
  end

  test "a new message's notify list and @ menu offer the team only" do
    sign_in_as members(:person)
    get new_project_message_path(@alpha)
    assert_response :success
    assert_select ".notify-picker__member", text: /Sam Teammate/
    assert_select ".notify-picker__member", text: /Clara Client/, count: 0
    assert_select "lexxy-prompt lexxy-prompt-item[search='Clara Client']", count: 0
    assert_select "lexxy-prompt lexxy-prompt-item[search='Sam Teammate']"

    get project_card_path(@alpha, cards(:hang_doors))
    assert_select "lexxy-prompt lexxy-prompt-item[search='Clara Client']", count: 0
    get project_card_path(@alpha, @card)
    assert_select "lexxy-prompt lexxy-prompt-item[search='Clara Client']"
  end

  test "a new check-in's participant list is the team only" do
    sign_in_as members(:person)
    get new_project_check_in_path(@alpha)
    assert_response :success
    assert_select "input[name='check_in[participant_ids][]'][value='#{members(:teammate).id}']"
    assert_select "input[name='check_in[participant_ids][]'][value='#{@clara.id}']", count: 0
  end

  test "a check-in answer's comment form offers the team only in its @ menu" do
    check_in = CheckIn.start(project: @alpha, by: members(:person), question: "What moved?")
    answer = check_in.answer(by: members(:teammate), body: "<p>Walls framed</p>")
    assert answer.persisted?

    sign_in_as members(:person)
    get project_check_in_path(@alpha, check_in)
    assert_response :success
    assert_select "##{dom_id(answer, :new_comment)} lexxy-prompt-item[search='Sam Teammate']"
    assert_select "lexxy-prompt-item[search='Clara Client']", count: 0
  end

  test "a client removed from their only project keeps the client dock and profile and starts nothing" do
    @alpha.remove_member!(@clara, by: members(:person))
    sign_in_as @clara
    get projects_path
    assert_select ".dock__nav a.dock__place", count: 1
    get agents_path
    assert_response :forbidden
    assert_no_difference("Project.count") { post projects_path, params: { project: { name: "Mine now" } } }
    assert_response :forbidden
  end
end
