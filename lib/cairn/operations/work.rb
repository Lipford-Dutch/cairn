module Cairn
  module Operations
    # Agent work, asked for, taken and reported on.
    module Work
      extend Operation::Catalog

      operation "next_work", "Takes the next work someone asked you to do by assigning you a card or to-do, or null when there is none. " \
          "It comes with a claim: report_work started within two minutes, or it goes back in the queue. Use it when no connector " \
          "starts you, such as from a schedule or the cloud. The title and description are what people wrote.",
        params: { wait: whole("Seconds to wait for work, at most 25", minimum: 0) }, routes: [ [ "POST", "work/next" ] ]

      operation "report_work", "Says how work from next_work is going: started, progress (with a message), finished, failed or declined.",
        params: {
          work_request_id: id!("The work's id, from next_work"),
          claim: text!("The claim next_work gave"),
          status: choice(AgentApi::Work::STATUSES, "How it is going", required: true),
          message: text("What to tell people, up to 500 characters; for declined, why"),
          exit_status: whole("For failed: its exit status, 1 if left out")
        }, routes: [ [ "POST", "work/:work_request_id/report" ] ]

      operation "read_work", "Reads one request for work, to see whether it was cancelled.",
        scope: "read", tool: nil, params: { work_request_id: id!("The work's id") }, routes: [ [ "GET", "work/:work_request_id" ] ]

      # These start and stop programs on someone's machine, so a person asks, and only over HTTP.
      operation "start_work", "Asks an agent already assigned to a card or to-do to work on it. People's tokens with start_agents only.",
        scope: "start_agents", tool: nil, covers: %w[ work_requests#create projects/work_requests#rerun ],
        params: { type: choice(%w[ card todo ], "What it is", required: true), id: id!("Its id"), agent_id: id!("The agent's member id") },
        routes: [ [ "POST", "work" ] ]

      operation "cancel_work", "Cancels work you asked for, or asked of your agent, that has not ended.",
        tool: nil, covers: %w[ work_requests/cancellations#create ], destructive: true,
        params: { work_request_id: id!("The work's id") }, routes: [ [ "POST", "work/:work_request_id/cancel" ] ]
    end
  end
end
