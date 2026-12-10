require "test_helper"

# How many connectors may hold a Puma thread at once.
class CairnWorkWaitingTest < ActiveSupport::TestCase
  def slots(env)
    Cairn::Work::Waiting.slots(env)
  end

  test "two connectors wait by default, leaving three of Puma's five threads for pages" do
    assert_equal 2, slots({})
    assert_equal 2, slots({ "RAILS_MAX_THREADS" => "10" })
    assert_match(/ENV\.fetch\("RAILS_MAX_THREADS", 5\)/, Rails.root.join("config/puma.rb").read)
  end

  test "CAIRN_CONNECTOR_WAITS sets it, but always leaves a thread for pages" do
    assert_equal 0, slots({ "CAIRN_CONNECTOR_WAITS" => "0" })
    assert_equal 4, slots({ "CAIRN_CONNECTOR_WAITS" => "4" })
    assert_equal 4, slots({ "CAIRN_CONNECTOR_WAITS" => "5" })
    assert_equal 4, slots({ "CAIRN_CONNECTOR_WAITS" => "50" })
    assert_equal 7, slots({ "CAIRN_CONNECTOR_WAITS" => "7", "RAILS_MAX_THREADS" => "8" })
    assert_equal 1, slots({ "RAILS_MAX_THREADS" => "2" })
    assert_equal 1, slots({ "RAILS_MAX_THREADS" => "1" })
  end
end
