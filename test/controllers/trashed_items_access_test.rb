require "test_helper"

# A trashed item is out of reach until it is restored: no web route but the
# Trash Bin's own reads or changes it, or what hangs off it (steps, comments,
# votes, reactions, labels), and its files are not served. The first test walks
# every project route naming an item, so a new route is covered by default.
class TrashedItemsAccessTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @alpha = projects(:alpha)
    @card = cards(:frame_walls)
    @step = steps(:studs)
    @todo = todos(:nails)
    @message = messages(:kickoff)
    @note = notes(:spec)
    @file = upload_to_project(@alpha, "photo.png", by: @pat)
    @link = ProjectLink.add(project: @alpha, by: @pat, url: "https://example.com/plans", title: "Plans")
    @label = Label.create_for(project: @alpha, by: @pat, name: "Urgent", color: "coral")
    @card.add_label(@label, by: @pat)
    @github_link = GithubLink.add(card: @card, url: "https://github.com/a/b/pull/1", by: @pat)
    @card.start_vote(by: @pat).cast_ballot(by: @pat, choice: "approve")
    @message.start_vote(by: @pat)
    @comment = @card.comment(by: @pat, body: "<p>On the card</p>")
    @note.revise(by: @pat, body: "<p>Second version</p>")
    @items = [ @card, @todo, @message, @note, @file, @link ]
  end

  # What a route's path names, by parameter; :id is by controller.
  def trashed_ids
    { "card_id" => @card, "todo_id" => @todo, "message_id" => @message, "note_id" => @note,
      "project_file_id" => @file, "project_link_id" => @link, "step_id" => @step, "comment_id" => @comment }
  end

  def trashed_by_controller
    { "cards" => @card, "todos" => @todo, "messages" => @message, "notes" => @note, "steps" => @step,
      "project_files" => @file, "project_links" => @link, "comments" => @comment }
  end

  # The other :id of a route that already names an item.
  def nested_ids
    { "card_labels" => @label, "github_links" => @github_link, "cards/blockers" => cards(:hang_doors),
      "note_revisions" => @note.revisions.first }
  end

  # Each route of a project whose path names an item that can be in the
  # trash, with the path filled in. The Trash Bin's own routes are left out.
  def item_routes
    Rails.application.routes.routes.filter_map do |route|
      names = route.path.required_names - [ "project_id" ]
      controller = route.defaults[:controller]
      next unless route.verb.present? && route.path.required_names.include?("project_id") && !route.path.spec.to_s.start_with?("/api/")
      next if controller == "trash"

      records = names.to_h { |name| [ name, trashed_ids[name] || (name == "id" ? trashed_by_controller[controller] || nested_ids[controller] : nil) ] }
      next unless (names & trashed_ids.keys).any? || trashed_by_controller.key?(controller) && names.include?("id")

      assert_empty records.select { |_, record| record.nil? }.keys, "say what #{route.path.spec} names in this test"
      path = route.path.spec.to_s.sub("(.:format)", "").sub(":project_id", @alpha.id.to_s)
      [ route.verb.downcase.to_sym, path.gsub(/:(\w+)/) { records.fetch($1).id.to_s } ]
    end
  end

  # Something each write would accept on an item that is not in the trash.
  def params
    { step: { title: "Changed" }, card: { title: "Changed" }, todo: { title: "Changed" }, message: { title: "Changed" },
      note: { title: "Changed" }, project_file: { filename: "changed.png" }, project_link: { title: "Changed" },
      comment: { body: "<p>Changed</p>" }, vote: { quorum: 1 }, ballot: { choice: "block" }, emoji: "🎉",
      label: { name: "New", color: "cobalt" }, github_link: { url: "https://github.com/a/b/pull/2" },
      placement: { column_id: columns(:alpha_doing).id, position: 0 }, blocker_id: cards(:hang_doors).id, position: 0,
      transfer: { mode: "duplicate", column_id: columns(:alpha_todo).id, todo_list_id: todo_lists(:later).id } }
  end

  def snapshot
    counts = [ Card, Step, Todo, Message, Note, NoteRevision, Comment, Vote, Reaction, CardLabel, Label, GithubLink, CardDependency,
      Subscription, ShareLink, WorkRequest ].to_h { |model| [ model.name, model.count ] }
    records = @items + [ @step, @comment, @github_link, @card.vote, @message.vote, *@card.vote.ballots ]
    counts.merge(records.to_h { |record| [ record.to_gid.to_s, record.class.find_by(id: record.id)&.attributes ] })
  end

  def trash_all
    @items.each { |item| item.trash!(by: @pat) }
  end

  test "no route that names a trashed item reads or changes it" do
    trash_all
    sign_in_as @pat
    before = snapshot
    routes = item_routes
    assert_operator routes.size, :>=, 40

    open = routes.reject do |verb, path|
      process verb, path, params: (params unless verb == :get)
      # Moving or duplicating says why it was refused on the page it goes back to.
      response.status.in?([ 403, 404 ]) || (path.end_with?("/transfer") && flash[:alert].to_s.include?("in the trash"))
    end
    assert_empty open
    assert_empty before.to_a - snapshot.to_a
  end

  test "routes that name a trashed item in their parameters do not change it" do
    agent = members(:pats_agent)
    @alpha.memberships.create!(member: agent)
    @card.revise(by: @pat, assignee_ids: [ agent.id ])
    trash_all
    sign_in_as @pat
    before = snapshot

    { "Card" => @card, "Todo" => @todo, "Message" => @message, "Note" => @note, "ProjectFile" => @file, "ProjectLink" => @link }.each do |type, item|
      patch project_client_visibility_path(@alpha), params: { item_type: type, item_id: item.id, visible: "1" }
      assert_response :not_found, type
      post project_share_links_path(@alpha), params: { shareable_type: type, shareable_id: item.id }
      assert_response :not_found, type
      patch project_subscriptions_path(@alpha), params: { subscribable_type: type, subscribable_id: item.id, subscribed: "0" }
      assert_includes [ 403, 404 ], response.status, type
    end
    post project_work_requests_rerun_path(@alpha), params: { item_type: "card", item_id: @card.id, agent_id: agent.id }
    assert_response :forbidden
    post work_requests_path, params: { item_type: "card", item_id: @card.id, agent_id: agent.id }
    assert_response :forbidden
    get project_linked_records_path(@alpha), params: { card_id: @card.id }
    assert_response :not_found
    assert_empty before.to_a - snapshot.to_a
  end

  test "a trashed item is not exported as Markdown, by the team or a client it was shown to" do
    quinn = members(:other)
    @alpha.memberships.create!(member: quinn, role: "client")
    [ @card, @message, @note, @todo.todo_list ].each { |item| item.update!(visible_to_clients: true) }
    paths = { "cards" => @card, "todos" => @todo, "messages" => @message, "notes" => @note }
      .map { |kind, item| project_markdown_export_path(@alpha, kind, item, format: :md) }

    [ @pat, quinn ].each do |member|
      sign_in_as member
      paths.each { |path| get path; assert_response :success, "#{member.name} #{path}" }
    end
    trash_all
    [ @pat, quinn ].each do |member|
      sign_in_as member
      paths.each { |path| get path; assert_response :not_found, "#{member.name} #{path}" }
    end
  end

  test "a trashed item's files, and those in its comments, are not served until it is restored" do
    on_card, on_comment = upload_file("notes.txt", by: @pat), upload_file("drawing.svg", by: @pat)
    assert @card.revise(by: @pat, description: embed(on_card))
    assert @card.comment(by: @pat, body: embed(on_comment)).persisted?
    paths = [ on_card, on_comment, @file.file.blob ].map { |blob| file_url(blob) }
    sign_in_as @pat

    paths.each { |path| get path; assert_response :success, path }
    trash_all
    paths.each { |path| get path; assert_response :not_found, path }
    [ @card, @file ].each { |item| item.restore_from_trash!(by: @pat) }
    paths.each { |path| get path; assert_response :success, path }
  end

  test "Activity names a trashed item but not what comments on it said, to the team or a client" do
    quinn = members(:other)
    @alpha.memberships.create!(member: quinn, role: "client")
    @card.update!(visible_to_clients: true)
    [ @pat, quinn ].each do |member|
      sign_in_as member
      get activity_path
      assert_match "On the card", response.body, member.name
    end
    trash_all
    [ @pat, quinn ].each do |member|
      sign_in_as member
      # A client has no page for one project's activity.
      [ activity_path, (project_activity_path(@alpha) if member == @pat) ].compact.each do |path|
        get path
        assert_response :success
        assert_match @card.title, response.body
        assert_no_match "On the card", response.body, "#{member.name} #{path}"
        assert_select "a.event__item[href=?]", project_card_path(@alpha, @card), count: 0
      end
    end
  end

  test "work on a trashed item reads cancelled, without its description, to every reader until it is restored" do
    connector = bearer(connector_token_for(@pat))
    token = agent_token_on(@alpha)
    person_token = AccessToken.issue_personal!(@pat, name: "Script", by: @pat).last
    @card.revise(by: @pat, description: "<p>Door code 4711</p>")
    request = assign_agent(@card)
    readers = {
      "connector" => -> { get "/api/connector/work/#{request.id}", headers: connector },
      "agent over HTTP" => -> { get "/api/work/#{request.id}", headers: bearer(token) },
      "person over HTTP" => -> { get "/api/work/#{request.id}", headers: bearer(person_token) },
      "MCP" => -> { mcp_read_work(token, request) }
    }
    readers.each { |name, read| read.call; assert_match "4711", response.body, name }

    @card.trash!(by: @pat)
    readers.each do |name, read|
      read.call
      assert_response :success, name
      assert_match "cancelled", response.body, name
      assert_no_match "4711", response.body, name
    end
    @card.restore_from_trash!(by: @pat)
    readers.each { |name, read| read.call; assert_match "4711", response.body, name }

    @card.trash!(by: @pat)
    @card.purge!(by: @pat)
    readers.each { |name, read| read.call; assert_no_match "4711", response.body, name }
  end

  private
    def mcp_read_work(token, request)
      post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "read_work", arguments: { work_request_id: request.id } } }.to_json,
        headers: bearer(token).merge("Content-Type" => "application/json", "Accept" => "application/json, text/event-stream")
    end
end
