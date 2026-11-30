require "test_helper"

# A person's connector token: shown once, kept as a digest, revocable, and
# never an agent token.
class ConnectorTokenTest < ActiveSupport::TestCase
  setup { @pat = members(:person) }

  test "it is shown once and only its digest is kept" do
    record, token = ConnectorToken.issue!(@pat, name: "Laptop", by: @pat)
    assert_match(/\Acairnc_[1-9A-HJ-NP-Za-km-z]{43}\z/, token)
    assert_not_equal token, record.digest
    assert_equal record, ConnectorToken.authenticate(token)
  end

  test "a token issued before the rename, with the pmbc_ prefix, still works: only its digest is looked up" do
    old_token = "pmbc_" + SecureRandom.base58(43)
    record = ConnectorToken.create!(member: @pat, name: "Older laptop", digest: AgentToken.digest_of(old_token))
    assert_equal record, ConnectorToken.authenticate(old_token)
  end

  test "only its person makes or revokes one, and only for a person" do
    assert_raises(NotAllowed) { ConnectorToken.issue!(@pat, name: "Laptop", by: members(:owner)) }
    assert_raises(NotAllowed) { ConnectorToken.issue!(members(:pats_agent), name: "Bot", by: members(:pats_agent)) }
    record, _token = ConnectorToken.issue!(@pat, name: "Laptop", by: @pat)
    assert_raises(NotAllowed) { record.revoke!(by: members(:owner)) }
  end

  test "a revoked token, or one whose person was removed, does not work" do
    record, token = ConnectorToken.issue!(@pat, name: "Laptop", by: @pat)
    record.revoke!(by: @pat)
    assert_nil ConnectorToken.authenticate(token)

    token = connector_token_for(@pat)
    @pat.update!(removed_at: Time.current)
    assert_nil ConnectorToken.authenticate(token)
  end

  test "connector and agent tokens are not interchangeable" do
    agent_token = AgentToken.issue!(members(:pats_agent))
    connector = connector_token_for(@pat)
    assert_nil ConnectorToken.authenticate(agent_token)
    assert_nil AgentToken.authenticate(connector)
  end

  test "using it checks its connector in" do
    record, token = ConnectorToken.issue!(@pat, name: "Laptop", by: @pat)
    assert_not ConnectorToken.checked_in_for?(@pat)
    ConnectorToken.authenticate(token)
    assert ConnectorToken.checked_in_for?(@pat)
    assert record.reload.last_used_at
  end
end
