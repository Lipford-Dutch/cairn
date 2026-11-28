# Work requests for tests (M9): Pat's agent on Alpha, assigned to an item by
# someone, and a connector token for a person.
module WorkTestHelper
  # Assigns the agent to the card or to-do as by, keeping its other assignees.
  def assign_agent(item, agent: members(:pats_agent), by: members(:person))
    item.project.memberships.find_or_create_by!(member: agent)
    assert item.revise(by: by, assignee_ids: item.assignees.ids | [ agent.id ]), item.errors.full_messages.to_sentence
    item.work_requests.where(agent: agent).order(:id).last
  end

  def connector_token_for(person = members(:person), name: "Laptop")
    ConnectorToken.issue!(person, name: name, by: person).last
  end
end
