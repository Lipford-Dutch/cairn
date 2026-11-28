require "test_helper"

# Simultaneous moves on real separate connections (no test transaction), so
# each thread's move commits for the others to see, as on a busy board.
class CardConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  WORKERS = 4
  MOVES = 40

  setup do
    @pat = members(:person)
    @board = Board.start(project: projects(:alpha), by: @pat, name: "Busy board")
    @columns = @board.columns.to_a
    @ids = 24.times.map { |i| @columns[i % 3].add_card(by: @pat, title: "Card #{i}").id }
  end

  # Nothing here is rolled back, so remove what the cards left behind as well:
  # their events (they would sit in Alpha's activity feed for later tests in
  # this worker) and their search entries.
  teardown do
    cards = Card.where(board: @board).to_a
    Event.where(eventable: cards).delete_all
    cards.each { |card| SearchEntry.remove(card) }
    Card.where(board: @board).delete_all
    Column.where(board: @board).delete_all
    @board.delete
  end

  # Separate processes on the one database file, as several Puma workers or
  # an API client beside the web UI would be. Threads in one Ruby process
  # interleave too rarely to test this.
  test "simultaneous moves keep every card exactly once, in a gapless order" do
    ActiveRecord::Base.connection_pool.disconnect!
    pids = WORKERS.times.map do |n|
      fork do
        ActiveRecord::Base.establish_connection
        random = Random.new(n)
        MOVES.times do
          card = Card.find(@ids.sample(random: random))
          card.move_to(Column.find(@columns.sample(random: random).id), position: random.rand(0..30), by: @pat)
        end
        exit!(0)
      rescue Exception => error # rubocop:disable Lint/RescueException
        warn "worker #{n}: #{error.class}: #{error.message}"
        exit!(1)
      end
    end
    statuses = pids.map { |pid| Process.wait2(pid).last }
    ActiveRecord::Base.establish_connection

    assert statuses.all?(&:success?), "every worker finished its moves"
    placed = Card.where(board: @board).active.order(:column_id, :position).pluck(:column_id, :id, :position)
    assert_equal @ids.sort, placed.map(&:second).sort, "every card is present exactly once"
    @columns.each do |column|
      positions = placed.select { |col, _, _| col == column.id }.map(&:third)
      assert_equal (0...positions.size).to_a, positions, "#{column.name} has a gapless order"
    end
  end
end
