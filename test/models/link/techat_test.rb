require "test_helper"

# The cairn <-> techat profile (Link v1 SPEC §12) from Cairn's side: the
# events a linked chat hears, checked against the profile's schema; linking a
# project to a room; previews of projects, cards and to-dos; links mirrored
# from the chat; and that a connection can never start an agent.
class Link::TechatTest < ActiveSupport::TestCase
  setup do
    @connection, = techat_connection
    @alpha = projects(:alpha)
    @room = link_room(@connection, @alpha)
    @pat = members(:person)
  end

  def events_of(type)
    @connection.events.where(event_type: type).order(:id).map(&:envelope)
  end

  def assert_profile_event(envelope)
    assert Link::Schema.valid?("cairn-techat-events", envelope), "#{envelope["type"]}: #{Link::Schema.errors("cairn-techat-events", envelope).to_sentence}"
    assert_equal [ [ "techat", "room", "14" ] ], envelope["links"].map { |link| link.values_at("app", "type", "id") }
  end

  # --- Security invariants (SPEC §2.5, §12.1) ---

  test "a connection never passes Access: it sees, changes and starts nothing" do
    agent = members(:pats_agent)
    @alpha.memberships.find_or_create_by!(member: agent)
    owner_paired, = techat_connection(peer_instance_id: "inst_01JF8Z7T6U5V4W3X2Y1Z0A9B8D", created_by: @pat)
    [ @connection, owner_paired ].each do |connection|
      access = Access.new(connection)
      assert_not access.start?(agent), "a connection never starts an agent"
      assert_not access.see?(@alpha)
      assert_not access.change?(cards(:frame_walls))
      assert_not access.team_on?(@alpha)
      assert_empty access.projects
    end
    assert Access.new(@pat).start?(agent), "the agent's owner still may"
  end

  # --- Events (SPEC §12.4) ---

  test "a card moving to another column tells the linked room, with the columns' names" do
    card = cards(:frame_walls)
    card.move_to(columns(:alpha_doing), position: 0, by: @pat)
    event = events_of("card.moved").sole
    assert_profile_event event
    assert_equal [ "To do", "Doing" ], event["data"].values_at("from_column", "to_column")
    assert_equal [ "card", card.id.to_s ], event["subject"].values_at("type", "id")
    assert_equal "#{CAIRN_ORIGIN}/projects/#{@alpha.id}/cards/#{card.id}", event.dig("data", "card", "url")

    card.move_to(columns(:alpha_doing), position: 1, by: @pat)
    assert_equal 1, events_of("card.moved").size, "reordering within a column is no move"
  end

  test "a card moved, a list completed, the hill and an archive each fit the profile; project.restored and project.created are not sent" do
    cards(:frame_walls).move_to(columns(:alpha_done), position: 0, by: @pat)
    list = todo_lists(:punch)
    list.todos.reject(&:completed?).each { |todo| todo.reload.complete!(by: @pat) }
    HillChartPoint.place(trackable: list, by: @pat, position: 30)
    HillChartPoint.place(trackable: list, by: @pat, position: 60)
    HillChartPoint.place(trackable: list, by: @pat, position: 100)
    @alpha.archive!(by: @pat)
    @alpha.restore!(by: @pat)
    Link::Outbox.project_created(@alpha, template: nil)

    types = @connection.events.order(:id).pluck(:event_type)
    assert_equal %w[ card.moved todo_list.completed hill_chart.milestone hill_chart.milestone project.archived ], types
    @connection.events.each { |event| assert_profile_event event.envelope }
    assert_equal [ "over_the_hill", "done" ], events_of("hill_chart.milestone").map { |event| event.dig("data", "milestone") }
  end

  test "a check-in answer tells the room how many answered, never what they wrote" do
    check_in = check_ins(:weekly_alpha)
    check_in.participants << @pat unless check_in.participants.include?(@pat)
    body = "<p>Secret plans for the Henderson remodel</p>"
    check_in.answer(by: @pat, body: body)
    event = events_of("check_in.answered").sole
    assert_profile_event event
    assert_equal [ check_in.question, 1 ], [ event.dig("data", "check_in", "question"), event.dig("data", "answered_count") ]
    assert_not_includes event.to_json, "Henderson"
    assert_not_includes event.to_json, @pat.email_address

    check_in.answer(by: @pat, body: "<p>Changed my mind</p>")
    assert_equal 1, events_of("check_in.answered").size, "editing an answer is not a new one"
  end

  test "activity goes to rooms only, never to a message or thread an item came from" do
    card = cards(:frame_walls)
    @connection.external_links.create!(project: @alpha, card: card, remote_app: "techat", remote_type: "message", remote_id: "msg_904",
      remote_url: "#{TECHAT_ORIGIN}/rooms/14/messages/msg_904", title: "Safari thread")
    card.move_to(columns(:alpha_doing), position: 0, by: @pat)
    assert_equal [ "room" ], events_of("card.moved").sole["links"].map { |link| link["type"] }

    @room.destroy!
    card.move_to(columns(:alpha_done), position: 0, by: @pat)
    assert_equal 1, events_of("card.moved").size, "a project with no room hears nothing"
  end

  test "a rapport connection on the same project does not hear card moves or check-ins" do
    rapport, = link_connection
    link_deal(rapport, @alpha)
    cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: @pat)
    assert_empty rapport.events
    assert_equal 1, @connection.events.count
  end

  # --- Linking a room (SPEC §12.2) ---

  test "a team member links a room by its address; linking it again does nothing; unlinking tells the chat" do
    @room.destroy!
    url = "#{TECHAT_ORIGIN}/rooms/15"
    link = with_fake_peer(->(sent) { [ 200, techat_room_preview(JSON.parse(sent[:body]).dig("refs", 0, "url"), id: "15", title: "Launch") ] }) do |requests|
      Link::RoomLink.new(@alpha, by: @pat).link!(url).tap do
        assert_equal [ "/api/link/v1/previews", Link::Client::PREVIEW_TIMEOUT ], requests.sole.values_at(:path, :timeout)
      end
    end
    assert_equal [ "room", "15", "Launch", false ], link.values_at(:remote_type, :remote_id, :title, :visible_to_clients)
    created = events_of("link.created").sole
    assert Link::Schema.valid?("cairn-techat-events", created), created.to_json
    assert_equal [ [ "techat", "room", "15" ] ], created["links"].map { |ref| ref.values_at("app", "type", "id") }
    assert_equal [ "cairn", "project", @alpha.id.to_s ], created["subject"].values_at("app", "type", "id")
    assert_equal({}, created["data"])

    with_fake_peer(->(sent) { [ 200, techat_room_preview(JSON.parse(sent[:body]).dig("refs", 0, "url"), id: "15", title: "Launch") ] }) do
      assert_no_difference -> { Link::ExternalLink.count } do
        assert_equal link, Link::RoomLink.new(@alpha, by: @pat).link!(url)
      end
    end
    assert_equal 1, events_of("link.created").size

    Link::RoomLink.new(@alpha, by: @pat).unlink!(link)
    assert_not Link::ExternalLink.exists?(link.id)
    deleted = events_of("link.deleted").sole
    assert Link::Schema.valid?("cairn-techat-events", deleted), deleted.to_json
  end

  test "linking refuses what is not a room in a connected chat, and anyone not on the team" do
    preview = ->(type) { ->(sent) { [ 200, techat_room_preview(JSON.parse(sent[:body]).dig("refs", 0, "url"), type: type, id: "thr_201") ] } }
    with_fake_peer(preview.("thread")) do
      assert_raises(Link::RoomLink::Failed) { Link::RoomLink.new(@alpha, by: @pat).link!("#{TECHAT_ORIGIN}/rooms/14/threads/thr_201") }
    end
    with_fake_peer(->(sent) { [ 200, { protocol: "link/v1", cache_seconds: 300, previews: [ { ref: { url: JSON.parse(sent[:body]).dig("refs", 0, "url") }, preview: nil } ] } ] }) do
      assert_raises(Link::RoomLink::Failed) { Link::RoomLink.new(@alpha, by: @pat).link!("#{TECHAT_ORIGIN}/rooms/99") }
    end
    with_fake_peer(->(_sent) { flunk "no other address is asked" }) do
      assert_raises(Link::RoomLink::Failed) { Link::RoomLink.new(@alpha, by: @pat).link!("https://elsewhere.example.com/rooms/1") }

      client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "client-pass-1")
      @alpha.memberships.create!(member: client, role: "client")
      assert_raises(ActiveRecord::RecordNotFound) { Link::RoomLink.new(@alpha, by: client).link!("#{TECHAT_ORIGIN}/rooms/15") }
      assert_raises(ActiveRecord::RecordNotFound) { Link::RoomLink.new(@alpha, by: client).unlink!(@room) }
      assert_raises(ActiveRecord::RecordNotFound) { Link::RoomLink.new(@alpha, by: members(:other)).unlink!(@room) }
    end
    assert Link::ExternalLink.exists?(@room.id)
  end

  test "a paused or unpaired chat offers no room to link" do
    assert Link::RoomLink.available?
    @connection.pause!(by: members(:owner))
    assert_not Link::RoomLink.available?
    assert_nil Link::RoomLink.connection_for("#{TECHAT_ORIGIN}/rooms/14")
  end

  test "every link to a connected app is team-only" do
    link = @connection.external_links.build(project: @alpha, remote_app: "techat", remote_type: "room", remote_id: "16",
      remote_url: "#{TECHAT_ORIGIN}/rooms/16", visible_to_clients: true)
    assert_not link.valid?
    assert link.errors[:visible_to_clients].any?
  end

  # --- Previews (SPEC §12.5) ---

  test "previews of a linked project's project, card and to-do fit the profile; a to-do list is null for a chat" do
    card, todo, list = cards(:frame_walls), todos(:nails), todo_lists(:punch)
    refs = [ { "url" => "#{CAIRN_ORIGIN}/projects/#{@alpha.id}" }, { "type" => "card", "id" => card.id.to_s },
             { "url" => "#{CAIRN_ORIGIN}/projects/#{@alpha.id}/todos/#{todo.id}" }, { "type" => "project", "id" => projects(:beta).id.to_s } ]
    previews = Link::Previews.new(@connection, origin: CAIRN_ORIGIN)
    answer = previews.answer(refs).deep_stringify_keys
    assert Link::Schema.valid?("cairn-techat-previews-response", answer), Link::Schema.errors("cairn-techat-previews-response", answer).to_sentence
    found = answer["previews"].map { |item| item["preview"] }
    assert_equal [ "project", "card", "todo", nil ], found.map { |preview| preview&.dig("type") }
    assert_equal [ "Punch list", todo.completed? ? "Completed" : "Open" ], found[2].values_at("subtitle", "status")
    assert_not found[2].key?("progress")

    assert_nil previews.answer([ { "type" => "todo_list", "id" => list.id.to_s } ])[:previews].sole[:preview], "not a chat's kind of record"
  end

  # --- Links mirrored from the chat (SPEC §12.2) ---

  test "the chat's link.created mirrors a room onto a project or a to-do, team-only, and link.deleted takes it away" do
    @room.destroy!
    todo = todos(:nails)
    created = link_fixture("valid/cairn-techat-events/techat-link-created.json")
    created["source"]["instance_id"] = TECHAT_INSTANCE
    created["links"] = [ created["links"].first.merge("id" => @alpha.id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{@alpha.id}") ]
    on_todo = created.deep_dup.merge("id" => "evt_01JF91A000000000000000TODO",
      "links" => [ { "app" => "cairn", "type" => "todo", "id" => todo.id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{@alpha.id}/todos/#{todo.id}" } ])

    [ created, on_todo ].each { |envelope| receive(envelope) }
    assert_empty Link::ExternalLink.linked_to(@alpha), "nothing is linked until the team accepts"
    room = Link::ExternalLink.awaiting(@alpha).for_project_level.sole
    assert_equal [ "techat", "room", "14", false, true ], room.values_at(:remote_app, :remote_type, :remote_id, :visible_to_clients, :pending)
    assert_equal 2, Link::ExternalLink.awaiting(@alpha).count, "both wait for the team"
    assert_empty Link::ExternalLink.on_item(todo)
    Link::ExternalLink.awaiting(@alpha).each { |link| link.accept!(by: @pat) }
    assert_equal [ todo ], Link::ExternalLink.on_item(todo).map(&:todo)

    deleted = link_fixture("valid/cairn-techat-events/techat-link-deleted.json")
    deleted["source"]["instance_id"] = TECHAT_INSTANCE
    deleted["links"] = created["links"]
    receive(deleted)
    assert_empty Link::ExternalLink.linked_to(@alpha)
    assert_equal 1, Link::ExternalLink.on_item(todo).count
  end

  test "a room the chat links to a project waits: no previews, events or items until a team member accepts it" do
    @room.destroy!
    created = link_fixture("valid/cairn-techat-events/techat-link-created.json")
    created["source"]["instance_id"] = TECHAT_INSTANCE
    created["links"] = [ created["links"].first.merge("id" => @alpha.id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{@alpha.id}") ]
    receive(created)
    link = Link::ExternalLink.awaiting(@alpha).sole

    previews = Link::Previews.new(@connection, origin: CAIRN_ORIGIN)
    assert_nil previews.answer([ { "type" => "project", "id" => @alpha.id.to_s } ])[:previews].sole[:preview], "no previews"
    cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: @pat)
    assert_empty events_of("card.moved"), "no events"
    body = link_fixture("valid/cairn-techat-item-create-request/card-from-message.json").merge("project_id" => @alpha.id.to_s, "target_id" => nil)
    error = assert_raises(Link::Error) { Link::ItemCreate.new(@connection).call(@alpha.id.to_s, body) }
    assert_equal "not_found", error.code, "no items"

    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "client-pass-1")
    @alpha.memberships.create!(member: client, role: "client")
    assert_raises(ActiveRecord::RecordNotFound) { link.accept!(by: client) }
    assert_raises(ActiveRecord::RecordNotFound) { link.accept!(by: members(:other)) }
    assert link.reload.pending?

    link.accept!(by: @pat)
    assert_equal "project", previews.answer([ { "type" => "project", "id" => @alpha.id.to_s } ])[:previews].sole.dig(:preview, :type)
    cards(:frame_walls).move_to(columns(:alpha_done), position: 0, by: @pat)
    assert_equal 1, events_of("card.moved").size
    assert_equal true, Link::ItemCreate.new(@connection).call(@alpha.id.to_s, body)[:created]
  end

  test "declining a waiting room takes it away and tells the chat; linking it here accepts it" do
    @room.destroy!
    created = link_fixture("valid/cairn-techat-events/techat-link-created.json")
    created["source"]["instance_id"] = TECHAT_INSTANCE
    created["links"] = [ created["links"].first.merge("id" => @alpha.id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{@alpha.id}") ]
    receive(created)
    Link::ExternalLink.awaiting(@alpha).sole.decline!(by: @pat)
    assert_empty Link::ExternalLink.linked_to(@alpha)
    deleted = events_of("link.deleted").sole
    assert Link::Schema.valid?("cairn-techat-events", deleted), deleted.to_json
    assert_nil deleted["actor"], "the chat is not told who declined"
    assert_not deleted["subject"].key?("title"), "nor the title of a project it was never shown"
    assert_not_includes deleted.to_json, @alpha.name

    receive(created.merge("id" => "evt_01JF91A00000000000000AGAIN"))
    waiting = Link::ExternalLink.awaiting(@alpha).sole
    url = waiting.remote_url
    with_fake_peer(->(sent) { [ 200, techat_room_preview(JSON.parse(sent[:body]).dig("refs", 0, "url"), id: waiting.remote_id) ] }) do
      assert_equal waiting, Link::RoomLink.new(@alpha, by: @pat).link!(url)
    end
    assert_not waiting.reload.pending?
  end

  test "a link on one card opens that card to previews, not its project or anything else in it" do
    beta, card = projects(:beta), cards(:frame_walls)
    @connection.external_links.create!(project: @alpha, card: card, remote_app: "techat", remote_type: "message", remote_id: "msg_904",
      remote_url: "#{TECHAT_ORIGIN}/rooms/14/messages/msg_904", title: "Safari thread")
    @room.destroy!
    Card::Transfer.new(card: card, column: columns(:beta_todo), by: members(:owner)).call
    assert_equal beta, card.reload.project

    previews = Link::Previews.new(@connection, origin: CAIRN_ORIGIN)
    refs = [ { "type" => "project", "id" => beta.id.to_s }, { "type" => "card", "id" => cards(:beta_card).id.to_s },
             { "type" => "card", "id" => card.id.to_s }, { "type" => "project", "id" => @alpha.id.to_s } ]
    assert_equal [ nil, nil, "card", nil ], previews.answer(refs)[:previews].map { |item| item[:preview]&.dig(:type) }

    cards(:beta_card).move_to(columns(:beta_todo), position: 1, by: members(:owner))
    assert_empty @connection.events, "nor does it hear the project's events"
  end

  test "a chat event outside the profile is refused" do
    deal = link_fixture("valid/rapport-cairn-events/rapport-deal-won.json")
    deal["source"] = { "app" => "techat", "instance_id" => TECHAT_INSTANCE }
    assert_raises(Link::Error) { receive(deal) }
  end

  private
    def receive(envelope)
      body = envelope.to_json
      headers = Link::Signature.headers(@connection.incoming_signing_secret, envelope["id"], body)
      Link::Inbound.new(@connection).receive(body, id: headers["webhook-id"], timestamp: headers["webhook-timestamp"], signature: headers["webhook-signature"])
    end
end
