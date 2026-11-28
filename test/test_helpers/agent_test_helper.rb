# Agents for tests: Pat's agent on a project with a fresh token, and the
# headers an agent sends.
module AgentTestHelper
  def agent_token_on(project, agent: members(:pats_agent), read_only: false)
    project.memberships.find_or_create_by!(member: agent)
    AgentToken.issue!(agent, read_only: read_only)
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}" }
  end
end
