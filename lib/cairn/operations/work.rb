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

      operation "read_work", "Reads one request for work, from next_work or from a card's or to-do's work: how it stands, " \
          "who asked and when, and whether it was cancelled, by whom and why. Check it while you work so you stop when it is cancelled.",
        scope: "read", params: { work_request_id: id!("The work's id") }, routes: [ [ "GET", "work/:work_request_id" ] ]

      # These start and stop programs on someone's machine. start_agents is a
      # scope only a person's token has, so an agent is never offered start_work,
      # and only whoever asked or the agent's owner cancels: the same rules as HTTP.
      operation "start_work", "Asks an agent already assigned to a card or to-do to work on it. People's tokens with start_agents only.",
        scope: "start_agents", covers: %w[ work_requests#create projects/work_requests#rerun ],
        params: { type: choice(%w[ card todo ], "What it is", required: true), id: id!("Its id"), agent_id: id!("The agent's member id") },
        routes: [ [ "POST", "work" ] ]

      operation "cancel_work", "Cancels work that has not ended. Only whoever asked for it, or the agent's owner, can; an agent " \
          "cannot cancel its own work, so use report_work with failed or declined to stop it.",
        covers: %w[ work_requests/cancellations#create ], destructive: true,
        params: { work_request_id: id!("The work's id") }, routes: [ [ "POST", "work/:work_request_id/cancel" ] ]
    end
  end
end
