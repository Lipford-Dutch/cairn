require "test_helper"

# bin/cairn search, run in-process. scripts/accept.sh runs the real command.
class CairnSearchCommandTest < ActiveSupport::TestCase
  def run_search(*argv)
    out, err = StringIO.new, StringIO.new
    status = Cairn::SearchCommand.new(argv, stdout: out, stderr: err).run
    [ status, out.string, err.string ]
  end

  test "search rebuild fills the index from the records" do
    SearchEntry.connection.execute("DELETE FROM search_entries")
    assert_empty Search.new(members(:person), "frame").results

    status, out, _ = run_search("rebuild")
    assert_equal 0, status
    expected = SearchEntry::MODELS.sum { |name| name.constantize.count }
    assert_equal "Indexed #{expected} items\n", out
    assert_equal [ cards(:frame_walls) ], Search.new(members(:person), "frame").results.map(&:record)
  end

  test "anything else prints usage" do
    status, _, err = run_search
    assert_equal 2, status
    assert_match(/Usage:/, err)
  end
end
