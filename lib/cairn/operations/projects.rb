module Cairn
  module Operations
    # Projects and who is on them.
    module Projects
      extend Operation::Catalog

      TOOL = "manage_project".freeze

      operation "create_project", "Starts a project. An agent may only when its owner allowed it; its owner is put on it too.",
        scope: "manage", tool: TOOL, returns: :project, covers: %w[ projects#create ],
        params: { name: text!("The project's name"), description: text("What it is about") },
        routes: [ [ "POST", "projects" ] ]

      operation "update_project", "Renames or redescribes a project.",
        scope: "manage", tool: TOOL, returns: :project, covers: %w[ projects#update ], versioned: [ "project", :project_id ], idempotent: true,
        params: { project_id: id!("The project's id"), name: text("New name"), description: text("New description") },
        routes: [ [ "PATCH", "projects/:project_id" ] ]

      operation "archive_project", "Archives a project: it is read-only until restored.",
        scope: "manage", tool: TOOL, returns: :project, covers: %w[ projects/archives#create ], destructive: true, idempotent: true,
        params: { project_id: id!("The project's id") }, routes: [ [ "POST", "projects/:project_id/archive" ] ]

      operation "restore_project", "Restores an archived project.",
        scope: "manage", tool: TOOL, returns: :project, covers: %w[ projects/archives#destroy ],
        params: { project_id: id!("The project's id") }, routes: [ [ "DELETE", "projects/:project_id/archive" ] ]

      operation "add_member", "Puts someone on a project (list_items with addable_members says who).",
        scope: "manage", tool: TOOL, covers: %w[ projects/memberships#create ], idempotent: true,
        params: { project_id: id!("The project's id"), member_id: id!("Who to add"), role: choice(Membership::ROLES, "member (the default), or client for someone shown only what is marked for clients") },
        routes: [ [ "POST", "projects/:project_id/members" ] ]

      operation "change_member", "Makes someone on a project a client, or a team member again.",
        scope: "manage", tool: TOOL, covers: %w[ projects/memberships#update ], idempotent: true,
        params: { project_id: id!("The project's id"), member_id: id!("Who to change"), role: choice(Membership::ROLES, "Their new role", required: true) },
        routes: [ [ "PATCH", "projects/:project_id/members/:member_id" ] ]

      operation "remove_member", "Takes someone, and their agents, off a project.",
        scope: "manage", tool: TOOL, covers: %w[ projects/memberships#destroy ], destructive: true,
        params: { project_id: id!("The project's id"), member_id: id!("Who to take off") },
        routes: [ [ "DELETE", "projects/:project_id/members/:member_id" ] ]
    end
  end
end
