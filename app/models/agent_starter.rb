# A member an agent's owner allows, by name, to start the agent working by
# assigning it (M9). Only active people can be allowed; see Member::Work.
class AgentStarter < ApplicationRecord
  belongs_to :agent, class_name: "Member"
  belongs_to :member

  validates :member_id, uniqueness: { scope: :agent_id }
  validate { errors.add(:member, "must be an active person") unless member&.person? && member.active? }
end
