# How a work request reads on its item (M9) and Agent Command Center helpers (v0.4).
module WorkRequestsHelper
  def work_status(request)
    case request.status
    when "queued"
      if request.handed_out? then "Queued, taken by a connector"
      elsif request.waiting_for_connector? then "Queued, waiting for a connector"
      else "Queued"
      end
    when "started" then "Started #{l(request.started_at, format: :cairn)}"
    when "finished" then "Finished"
    when "failed" then "Failed: #{request.reason}"
    when "cancelled" then "Cancelled#{" by #{member_label(request.cancelled_by)}" if request.cancelled_by}#{": #{request.reason}" if request.reason}"
    end
  end

  def connector_presence_badge(token)
    if token.online?
      label = token.machine_name.present? ? "Online · #{token.machine_name}" : "Online"
      tag.span(class: "connector-presence connector-presence--online") do
        tag.span("", class: "connector-presence__dot", aria: { hidden: true }) + label
      end
    else
      tag.span(class: "connector-presence connector-presence--offline") do
        tag.span("", class: "connector-presence__dot", aria: { hidden: true }) + "Connector offline"
      end
    end
  end

  def agent_presence_badge(agent)
    token = agent.online_connector
    if token
      label = token.machine_name.present? ? "Online · #{token.machine_name}" : "Online"
      tag.span(class: "connector-presence connector-presence--online") do
        tag.span("", class: "connector-presence__dot", aria: { hidden: true }) + label
      end
    else
      tag.span(class: "connector-presence connector-presence--offline") do
        tag.span("", class: "connector-presence__dot", aria: { hidden: true }) + "Connector offline"
      end
    end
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

  def cli_setup_snippet(agent, token:)
    slug = "cairn-#{agent.name.parameterize.presence || "agent"}"
    %(claude mcp add --transport http #{slug} #{cairn_base_url}/mcp --header "Authorization: Bearer #{token}")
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
end
