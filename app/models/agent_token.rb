# An agent's token (cairn_...), an AccessToken in the same table. A read-only
# one can read everything its agent can, and change nothing.
class AgentToken < AccessToken
  PREFIX = AGENT_PREFIX

  alias_attribute :agent_id, :member_id
  belongs_to :agent, class_name: "Member", foreign_key: :member_id, inverse_of: :agent_tokens

  # The agent is the token's member, the same object.
  def agent
    member
  end

  def agent=(agent)
    self.member = agent
  end

  # Makes a token for the agent and returns it in plain form, this once.
  def self.issue!(agent, read_only: false)
    token = PREFIX + SecureRandom.base58(43)
    create!(agent: agent, name: agent.name, read_only: read_only, digest: digest_of(token))
    token
  end
end
