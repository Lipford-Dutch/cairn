module Cairn
  module Operations
    # What an operation returns, as JSON Schema: the fields a caller can
    # count on. There are always more than these.
    module Schemas
      extend self

      TEXT = { type: "string" }.freeze
      ID = { type: "integer" }.freeze
      FLAG = { type: "boolean" }.freeze
      VERSION = { type: "integer", description: "Send it back with a change to be refused if it is out of date" }.freeze
      OBJECT = { type: "object" }.freeze
      LIST = { type: "array", items: { type: "object" } }.freeze
      PATH = { type: "string", description: "Where it is in Cairn, relative to the install" }.freeze
      URL = { type: "string", format: "uri", description: "Where it is in Cairn, absolute; only when the install's CAIRN_URL is set" }.freeze
      PROJECT = { type: "object", properties: { id: ID, name: TEXT, archived: FLAG }, required: %w[ id name archived ] }.freeze

      ALL = {
        object: OBJECT,
        project: PROJECT,
        page: { type: "object", properties: { data: LIST, next_cursor: { type: %w[ string null ], description: "Null on the last page" } },
          required: %w[ data ] },
        item: { type: "object", properties: { type: TEXT, id: ID }, required: %w[ id ] },
        board: { type: "object", properties: { type: TEXT, id: ID, name: TEXT, project: PROJECT, archived: FLAG,
          finishing_column_id: { type: %w[ integer null ] }, lock_version: VERSION, columns: LIST },
          required: %w[ type id name project archived columns ] },
        card: { type: "object", properties: { type: TEXT, id: ID, title: TEXT, description: TEXT, project: PROJECT, column: OBJECT, archived: FLAG,
          priority: { type: %w[ string null ], enum: [ *Card::Priority::NAMES, nil ], description: "urgent, high, normal or low; null when unset" },
          milestone_id: { type: %w[ integer null ] },
          blocked: { type: "boolean", description: "Whether a card it is blocked by is unfinished" },
          blocked_by: { type: "array", items: { type: "object" }, description: "Cards it waits on: id, title, column, finished" },
          blocking: { type: "array", items: { type: "object" }, description: "Cards waiting on it: id, title, column, finished" },
          lock_version: VERSION, columns: LIST, assignees: LIST, labels: LIST, steps: LIST, comments: LIST, path: PATH, url: URL },
          required: %w[ type id title description project column lock_version columns assignees steps comments path ] },
        todo: { type: "object", properties: { type: TEXT, id: ID, title: TEXT, notes: TEXT, project: PROJECT, todo_list: OBJECT, completed: FLAG,
          lock_version: VERSION, assignees: LIST, comments: LIST, path: PATH, url: URL },
          required: %w[ type id title project todo_list completed lock_version path ] },
        todo_list: { type: "object", properties: { type: TEXT, id: ID, name: TEXT, project: PROJECT, archived: FLAG,
          milestone_id: { type: %w[ integer null ] }, lock_version: VERSION,
          open_todos: LIST, completed_todos: LIST, path: PATH, url: URL }, required: %w[ type id name project open_todos completed_todos path ] },
        milestone: { type: "object", properties: { type: TEXT, id: ID, name: TEXT, due_on: { type: %w[ string null ] }, project: PROJECT,
          done: ID, total: ID, percent: ID, cards_done: ID, cards_total: ID, todos_done: ID, todos_total: ID,
          lock_version: VERSION, path: PATH, url: URL },
          required: %w[ type id name project done total percent lock_version path ] },
        writing: { type: "object", properties: { type: TEXT, id: ID, title: TEXT, body: TEXT, project: PROJECT, draft: FLAG, lock_version: VERSION,
          comments: LIST, path: PATH, url: URL }, required: %w[ type id title body project draft lock_version path ] }
      }.freeze

      def for(operation)
        ALL.fetch(operation.returns || :object)
      end
    end
  end
end
