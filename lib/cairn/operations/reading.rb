module Cairn
  module Operations
    # Finding and reading things.
    module Reading
      extend Operation::Catalog

      PAGING = { limit: { type: "integer", minimum: 1, description: "How many to give, at most 200" },
        cursor: { type: "string", description: "next_cursor from the page before, to go on from there" } }.freeze

      operation "me", "Says who you are in Cairn, whose agent you are if you are one, and what your token allows.",
        scope: "read", routes: [ [ "GET", "me" ] ]

      operation "list_projects", "Lists the Cairn projects you are a member of, with their ids. Start here; then use read_project " \
          "to see a project's boards, cards, to-do lists, messages and docs.",
        scope: "read", params: PAGING, routes: [ [ "GET", "projects" ] ]

      operation "read_project", "Reads one project: its members, its boards with their columns and cards (ids, titles, places), " \
          "its to-do lists with their open to-dos, and its latest messages and docs. Use the ids it gives with read_item.",
        scope: "read", params: { project_id: id!("The project's id, from list_projects") }, returns: :project,
        routes: [ [ "GET", "projects/:project_id" ] ] do |api, project_id:|
        api.read_project(project_id)
      end

      operation "list_items", "Lists one kind of thing in a project, a page at a time: its boards, cards, to-do lists, to-dos, messages, " \
          "docs (type notes), folders, files, links, calendar events, labels, milestones, members, people you could add, or what is in its trash.",
        scope: "read", params: { type: choice(AgentApi::Listing::TYPES, "What to list", required: true), project_id: id!("The project's id"), **PAGING },
        routes: AgentApi::Listing::TYPES.map { |type| [ "GET", "projects/:project_id/#{type}", { type: type } ] }, returns: :page

      operation "read_item", "Reads one card, to-do, todo_list, milestone, message, doc (type note), project_file, project_link, calendar_event, " \
          "check_in_answer, board, check_in or work_request in full: its description or body, steps, assignees, comments and attached " \
          "files. Read a card before working on it or changing it; a card also lists its board's columns, which move_card needs, " \
          "and a card or to-do its agents' work, so you can see what is already running.",
        scope: "read", params: {
          type: choice(AgentApi::READ_TYPES, "What kind of item it is", required: true),
          id: id!("The item's id"),
          format: choice(%w[ json markdown ], "markdown gives a card, to-do, message or doc as one Markdown text")
        },
        routes: { "cards" => "card", "todos" => "todo", "todo_lists" => "todo_list", "milestones" => "milestone", "messages" => "message", "notes" => "note",
          "files" => "project_file", "links" => "project_link", "calendar_events" => "calendar_event",
          "check_in_answers" => "check_in_answer", "boards" => "board", "check_ins" => "check_in" }
          .map { |path, type| [ "GET", "#{path}/:id", { type: type } ] },
        returns: :item do |api, type:, id:, format: nil|
        api.read_item(type, id, format: format)
      end

      operation "my_assignments", "Lists the open cards, to-dos and card steps assigned to you, across every project you are on. " \
          "Check it to see what is yours to do.",
        scope: "read", routes: [ [ "GET", "assignments" ] ], &:assignments

      operation "search", "Searches every project you are on for cards, steps, to-dos, messages, docs and comments. " \
          "Each word matches as a prefix and every word must match; matched words come back in **bold**. " \
          "Use it to find an item by what it says, then read_item on the result's item to read it in full.",
        scope: "read", params: {
          query: text("The words to look for", required: true),
          project_id: id("Only this project, from list_projects"),
          kind: choice(::Search::KINDS, "Only this kind of item"),
          status: choice(::Search::STATUSES, "Only open or done items"),
          page: whole("Page of results, starting at 1", minimum: 1)
        },
        routes: [ [ "GET", "search" ] ], aliases: { query: :q } do |api, query: nil, **filters|
        api.search(query, **filters)
      end

      operation "list_check_ins", "Lists a project's automatic check-ins with their schedule, participants, current round date, " \
          "whether you have answered the current round, and the latest answers.",
        scope: "read", params: { project_id: id!("The project's id") }, routes: [ [ "GET", "projects/:project_id/check_ins" ] ] do |api, project_id:|
        api.list_check_ins(project_id)
      end

      operation "list_note_revisions", "Lists a doc's earlier versions, oldest first.",
        scope: "read", tool: nil, params: { note_id: id!("The doc's id") }, routes: [ [ "GET", "notes/:note_id/revisions" ] ], returns: :page

      operation "list_events", "Lists what happened in your projects after a point, oldest first: things added, moved, completed, commented on, " \
          "assigned, edited, trashed, and agents' work. Keep next_cursor and send it back as after to get only what is new; " \
          "leave after out to start from now with the most recent. wait holds the answer until something happens.",
        scope: "read", params: {
          after: { type: "integer", minimum: 0, description: "next_cursor from your last call" },
          wait: whole("Seconds to wait for something new, at most 25", minimum: 0),
          project_id: id("Only this project"),
          limit: whole("How many to give, at most 200", minimum: 1)
        }, routes: [ [ "GET", "events" ] ], returns: :page
    end
  end
end
