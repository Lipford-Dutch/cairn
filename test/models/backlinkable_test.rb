require "test_helper"

class BacklinkableTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @project = projects(:alpha)
  end

  test "a [[Title]] reference links to items of any kind with that title, in any case" do
    note = Note.write(project: @project, by: @pat, title: "Plan", body: "<p>See [[frame the WALLS]] and [[Kickoff]] and [[Buy nails]].</p>")
    targets = note.outgoing_item_links.map(&:target)
    assert_equal [ cards(:frame_walls), messages(:kickoff), todos(:nails) ].sort_by(&:title), targets.sort_by(&:title)
    assert_equal [ @project.id ], note.outgoing_item_links.map(&:project_id).uniq
  end

  test "a link to another item's page counts, but not one in another project" do
    card = cards(:frame_walls)
    body = %(<p><a href="/projects/#{@project.id}/notes/#{notes(:spec).id}">spec</a> and /projects/#{projects(:beta).id}/cards/#{cards(:beta_card).id}</p>)
    assert card.revise(by: @pat, description: body)
    assert_equal [ notes(:spec) ], card.outgoing_item_links.map(&:target)
  end

  test "editing the text brings the links in line, and itself is never linked" do
    note = Note.write(project: @project, by: @pat, title: "Spec two", body: "<p>[[Spec two]] [[Spec]]</p>")
    assert_equal [ notes(:spec) ], note.outgoing_item_links.map(&:target)

    note.revise(by: @pat, body: "<p>[[How-to]]</p>")
    assert_equal [ notes(:howto) ], note.reload.outgoing_item_links.map(&:target)
    assert_equal [ note ], notes(:howto).incoming_item_links.map(&:source)
  end

  test "titles in other projects are not matched" do
    message = Message.write(project: @project, by: @pat, title: "Look", body: "<p>[[Secret card]] [[Beta news]]</p>")
    assert_empty message.outgoing_item_links
  end

  test "a to-do's notes link too" do
    todo = todos(:nails)
    todo.revise(by: @pat, notes: "<p>For [[Hang the doors]]</p>")
    assert_equal [ cards(:hang_doors) ], todo.outgoing_item_links.map(&:target)
  end
end
