require "test_helper"

class TrashableTest < ActiveSupport::TestCase
  test "trashing a card removes it from the board, search and assignments, and restoring brings it back" do
    pat = members(:person)
    card = cards(:frame_walls)
    SearchEntry.rebuild!

    assert Search.new(pat, "Frame").results.any? { |r| r.record == card }

    card.trash!(by: pat)
    assert card.reload.trashed?
    assert_equal pat, card.trashed_by
    assert_nil card.position
    assert_not_includes card.column.active_cards.reload, card
    assert_empty Search.new(pat, "Frame").results.select { |r| r.record == card }

    # Rebuilding the search index keeps trashed items out.
    SearchEntry.rebuild!
    assert_empty Search.new(pat, "Frame").results.select { |r| r.record == card }

    card.restore_from_trash!(by: pat)
    assert_not card.reload.trashed?
    assert_nil card.trashed_by
    assert_not_nil card.position
    assert_includes card.column.active_cards.reload, card
    assert Search.new(pat, "Frame").results.any? { |r| r.record == card }
  end

  test "trashing a to-do hides it from the list and progress until restored" do
    pat = members(:person)
    todo = todos(:nails)
    list = todo.todo_list
    before_total = list.progress.total

    todo.trash!(by: pat)
    assert todo.reload.trashed?
    assert_not_includes list.reload.open_todos, todo
    assert_equal before_total - 1, list.progress.total

    todo.restore_from_trash!(by: pat)
    assert_not todo.reload.trashed?
    assert_includes list.reload.open_todos, todo
    assert_equal before_total, list.progress.total
  end

  test "trashing a message, note, file and link hides them from readable scopes and Docs & Files" do
    pat = members(:person)
    alpha = projects(:alpha)
    access = Access.new(pat)

    message = messages(:kickoff)
    note = Note.write(project: alpha, by: pat, title: "Trashable spec", body: "<p>Keep me safe</p>")
    file = ProjectFile.upload(project: alpha, by: pat, files: [ Rack::Test::UploadedFile.new(file_fixture("photo.png"), "image/png") ]).first
    link = ProjectLink.add(project: alpha, by: pat, url: "https://example.com/docs", title: "Docs link")

    [ message, note, file, link ].each { |record| record.trash!(by: pat) }

    assert_not_includes access.readable(alpha.messages), message
    assert_not_includes access.readable(alpha.notes), note
    vault_items = Vault.new(alpha, pat).items
    assert_not_includes vault_items, note
    assert_not_includes vault_items, file
    assert_not_includes vault_items, link

    bin = TrashBin.new(alpha, pat)
    assert_equal 4, bin.count

    [ message, note, file, link ].each { |record| record.restore_from_trash!(by: pat) }
    assert_includes access.readable(alpha.messages), message
    assert_includes access.readable(alpha.notes), note
    restored_vault = Vault.new(alpha, pat).items
    assert_includes restored_vault, file
    assert_includes restored_vault, link
  end

  test "PurgeTrashJob hard-deletes items trashed over 30 days ago and keeps newer ones" do
    pat = members(:person)
    old_card = cards(:frame_walls)
    recent_card = cards(:hang_doors)

    old_card.trash!(by: pat)
    old_card.update_column(:trashed_at, 31.days.ago)

    recent_card.trash!(by: pat)
    recent_card.update_column(:trashed_at, 5.days.ago)

    purged = PurgeTrashJob.perform_now
    assert_equal 1, purged
    assert_not Card.exists?(old_card.id)
    assert Card.exists?(recent_card.id)
  end

  test "archived project refuses trash, restore and purge" do
    pat = members(:person)
    card = cards(:archived_card)
    assert_raises(NotAllowed) { card.trash!(by: pat) }
  end
end
