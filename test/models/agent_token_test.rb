require "test_helper"

class AgentTokenTest < ActiveSupport::TestCase
  setup { @agent = members(:pats_agent) }

  test "tokens are long, random, and stored only as a digest" do
    tokens = Array.new(20) { AgentToken.issue!(@agent) }

    assert_equal 20, tokens.uniq.size
    tokens.each { |token| assert_operator token.length, :>=, 47 }
    stored = AgentToken.pluck(:digest)
    tokens.each do |token|
      assert_not_includes stored, token
      assert_includes stored, OpenSSL::Digest::SHA256.hexdigest(token)
    end
  end

  test "an unknown, blank, revoked or revoked agent's token does not authenticate" do
    token = AgentToken.issue!(@agent)
    assert AgentToken.authenticate(token)

    assert_nil AgentToken.authenticate(nil)
    assert_nil AgentToken.authenticate("")
    assert_nil AgentToken.authenticate(token.chop + (token.end_with?("a") ? "b" : "a"))

    AgentToken.find_by!(digest: AgentToken.digest_of(token)).update!(revoked_at: Time.current)
    assert_nil AgentToken.authenticate(token)

    second = AgentToken.issue!(@agent)
    @agent.update!(removed_at: Time.current)
    assert_nil AgentToken.authenticate(second)
  end

  test "a person's id never authenticates, even with a token row" do
    token = AgentToken.issue!(members(:person))
    assert_nil AgentToken.authenticate(token)
  end

  test "a read-only token marks its agent read-only" do
    assert_not AgentToken.authenticate(AgentToken.issue!(@agent)).agent.read_only?
    assert AgentToken.authenticate(AgentToken.issue!(@agent, read_only: true)).agent.read_only?
  end

  test "last use is recorded at most once a minute" do
    token = AgentToken.issue!(@agent)
    record = AgentToken.authenticate(token)
    first = record.reload.last_used_at
    assert first

    AgentToken.authenticate(token)
    assert_equal first, record.reload.last_used_at
  end
end
