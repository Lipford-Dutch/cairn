require "test_helper"

class AgentsErgonomicsTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @other = members(:other)
    @alpha = projects(:alpha)
    @beta = projects(:beta)
  end

  test "adding an agent with project checklist grants memberships and renders pre-filled snippets" do
    sign_in_as @pat
    get profile_path
    assert_response :ok
    assert_select "#agent-projects input[type=checkbox][value='#{@alpha.id}']"
    assert_select "#agent-projects input[type=checkbox][value='#{@beta.id}']", 0

    post agents_path, params: {
      agent: {
        name: "Codex Bot",
        read_only: "0",
        project_ids: [ @alpha.id.to_s, @beta.id.to_s ]
      }
    }
    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]

    agent = Member.agent.find_by!(name: "Codex Bot")
    assert_includes @alpha.members.reload, agent
    assert_not_includes @beta.members.reload, agent

    token = response.parsed_body.at_css("#agent-token").text.strip
    assert_match(/\Acairn_/, token)

    mcp_text = response.parsed_body.at_css("#snippet-mcp").text
    cli_text = response.parsed_body.at_css("#snippet-cli").text
    curl_text = response.parsed_body.at_css("#snippet-curl").text

    assert_includes mcp_text, token
    assert_includes mcp_text, "http://www.example.com/mcp"
    assert_includes cli_text, token
    assert_includes cli_text, "claude mcp add"
    assert_includes curl_text, token
    assert_includes curl_text, "http://www.example.com/api/projects"

    assert_select "[data-controller='clipboard'][data-action='clipboard#copy']", minimum: 4
  end

  test "rotating an agent token replaces the secret in place while preserving memberships and read_only" do
    agent, old_token = Member.add_agent!(owner: @pat, by: @pat, name: "Rotate Bot", read_only: true, project_ids: [ @alpha.id ])
    assert_includes @alpha.members, agent
    assert AgentToken.authenticate(old_token)

    sign_in_as @pat
    post rotate_agent_path(agent)
    assert_response :ok
    assert_equal "no-store", response.headers["Cache-Control"]

    new_token = response.parsed_body.at_css("#agent-token").text.strip
    assert_match(/\Acairn_/, new_token)
    assert_not_equal old_token, new_token

    assert_nil AgentToken.authenticate(old_token)
    auth = AgentToken.authenticate(new_token)
    assert_equal agent, auth.agent
    assert auth.read_only?, "rotation preserves read_only flag"
    assert_includes @alpha.members.reload, agent, "rotation preserves project memberships"

    assert_includes response.parsed_body.at_css("#snippet-mcp").text, new_token
    assert_includes response.parsed_body.at_css("#snippet-cli").text, new_token
    assert_includes response.parsed_body.at_css("#snippet-curl").text, new_token
  end

  test "another person cannot rotate someone else's agent token" do
    agent, old_token = Member.add_agent!(owner: @pat, by: @pat, name: "Private Bot")
    sign_in_as @other

    post rotate_agent_path(agent)
    assert_response :forbidden
    assert AgentToken.authenticate(old_token)
  end

  test "CLI rotate command rotates token in place" do
    agent, old_token = Member.add_agent!(owner: @pat, by: @pat, name: "CLI Bot", project_ids: [ @alpha.id ])
    out, err = StringIO.new, StringIO.new
    status = Cairn::AgentCommand.new([ "rotate", agent.id.to_s ], stdout: out, stderr: err).run

    assert_equal 0, status
    new_token = out.string.strip
    assert_match(/\Acairn_/, new_token)
    assert_not_equal old_token, new_token
    assert_nil AgentToken.authenticate(old_token)
    assert_equal agent, AgentToken.authenticate(new_token)&.agent
    assert_includes @alpha.members.reload, agent
  end
end
