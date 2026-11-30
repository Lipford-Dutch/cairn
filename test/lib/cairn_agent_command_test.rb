require "test_helper"

# bin/cairn agent, run in-process. scripts/accept.sh runs the real command.
class CairnAgentCommandTest < ActiveSupport::TestCase
  def run_agent(*argv)
    out, err = StringIO.new, StringIO.new
    status = Cairn::AgentCommand.new(argv, stdout: out, stderr: err).run
    [ status, out.string, err.string ]
  end

  test "agent add prints only the token on stdout, once" do
    status, out, err = run_agent("add", "--owner", "PAT@example.com", "--name", "Cli Bot")
    assert_equal 0, status
    token = out.strip
    assert_equal members(:person), AgentToken.authenticate(token).agent.owned_by
    assert_match(/Cli Bot \(Pat Person's agent\)/, err)
  end

  test "agent add --read-only makes a read-only token" do
    _, out, _ = run_agent("add", "--owner", "pat@example.com", "--name", "Reader", "--read-only")
    assert AgentToken.authenticate(out.strip).read_only?
  end

  test "agent add needs a person as owner" do
    assert_equal 1, run_agent("add", "--owner", "nobody@example.com", "--name", "X").first
    assert_equal 2, run_agent("add", "--name", "X").first
  end

  test "agent list and revoke" do
    _, out, _ = run_agent("list")
    assert_match(/Builder Bot\tpat@example.com/, out)

    status, out, _ = run_agent("revoke", members(:pats_agent).id.to_s)
    assert_equal 0, status
    assert_match(/Revoked/, out)
    assert_not members(:pats_agent).reload.active?
    assert_equal 1, run_agent("revoke", "0").first
  end
end
