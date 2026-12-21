# How a work request reads on its item (M9) and Agent Command Center helpers (v0.4).
module WorkRequestsHelper
  # An agent that asked for its own work this lately is shown as online.
  PULLING_FRESH = 15.minutes

  # A request's state in words, with its times in the reader's own zone.
  # Kept here so every page that shows agent work says it the same way.
  def work_status(request)
    case request.status
    when "queued"
      if request.handed_out? then request.taken_by_agent? ? "Queued, taken by the agent" : "Queued, taken by a connector"
      elsif request.waiting_for_agent? then "Queued, waiting for the agent to ask"
      elsif request.waiting_for_connector? then "Queued, waiting for a connector"
      else "Queued"
      end
    when "started" then safe_join([ "Started ", local_time_tag(request.started_at) ])
    when "finished" then "Finished"
    when "failed" then "Failed: #{request.reason}"
    when "cancelled" then "Cancelled#{" by #{member_label(request.cancelled_by)}" if request.cancelled_by}#{": #{request.reason}" if request.reason}"
    end
  end

  def connector_presence_badge(token)
    presence_badge(token.online?, token.online? ? online_label(token) : "Connector offline")
  end

  # An agent's owner's connector, or for an agent that asks for its own work
  # (next_work), when it last asked. An agent whose owner has no connector at
  # all works only through MCP and the API: that is not "offline", so it says
  # so plainly, with when its token was last used.
  def agent_presence_badge(agent)
    if (token = agent.online_connector)
      presence_badge(true, online_label(token))
    elsif agent.pulls_work?
      # One span, so the badge's flex gap does not split the words from the time.
      label = tag.span(safe_join([ "Pulling, asked ", local_time_tag(agent.work_asked_at) ]))
      presence_badge(agent.work_asked_at > PULLING_FRESH.ago, label)
    elsif without_connector?(agent)
      last = agent.agent_tokens.select { |agent_token| agent_token.revoked_at.nil? }.filter_map(&:last_used_at).max
      tag.span(class: "connector-presence connector-presence--none") do
        tag.span(safe_join([ "No connector · ", (last ? safe_join([ "Last active ", local_time_tag(last) ]) : "Never used") ]))
      end
    else
      presence_badge(false, "Connector offline")
    end
  end

  # Neither pulls its own work nor has an owner with a connector token.
  def without_connector?(agent)
    !agent.pulls_work? && !ConnectorToken.active.exists?(member_id: agent.owned_by_id)
  end

  def cairn_base_url
    (ENV["CAIRN_URL"].presence || request.base_url).chomp("/")
  end

  def mcp_setup_snippet(agent, token: nil)
    url = "#{cairn_base_url}/mcp"
    bearer_token = token.presence || "<YOUR_AGENT_TOKEN>"
    JSON.pretty_generate(
      mcpServers: {
        "cairn-#{agent.name.parameterize.presence || "agent"}" => {
          type: "http",
          url: url,
          headers: {
            Authorization: "Bearer #{bearer_token}"
          }
        }
      }
    )
  end

  def curl_setup_snippet(token:)
    %(curl -H "Authorization: Bearer #{token}" #{cairn_base_url}/api/projects)
  end

  def work_elapsed_time(request)
    since = request.started_at || request.created_at
    seconds = (Time.current - since).to_i.clamp(0, Float::INFINITY)
    if seconds < 60
      "#{seconds}s"
    elsif seconds < 3600
      "#{seconds / 60}m"
    else
      hours = seconds / 3600
      mins = (seconds % 3600) / 60
      mins.positive? ? "#{hours}h #{mins}m" : "#{hours}h"
    end
  end

  private
    def online_label(token)
      token.machine_name.present? ? "Online · #{token.machine_name}" : "Online"
    end

    def presence_badge(online, label)
      tag.span(class: "connector-presence connector-presence--#{online ? "online" : "offline"}") do
        tag.span("", class: "connector-presence__dot", aria: { hidden: true }) + label
      end
    end
end
