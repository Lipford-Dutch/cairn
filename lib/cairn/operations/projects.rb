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

      operation "create_milestone", "Creates an optional milestone in a project, with a name and optional target date.",
        tool: TOOL, returns: :milestone, covers: %w[ milestones#create ],
        params: {
          project_id: id!("The project's id"),
          name: text!("The milestone's name, up to 100 characters"),
          due_on: { type: %w[ string null ], description: "Optional target date as YYYY-MM-DD" }
        },
        routes: [ [ "POST", "projects/:project_id/milestones" ] ]

      operation "update_milestone", "Renames a milestone or changes its target date (pass null or empty string for due_on to clear it).",
        tool: TOOL, returns: :milestone, covers: %w[ milestones#update ], versioned: [ "milestone", :milestone_id ], idempotent: true,
        params: {
          milestone_id: id!("The milestone's id"),
          name: text("Its new name, up to 100 characters"),
          due_on: { type: %w[ string null ], description: "Target date as YYYY-MM-DD, or empty string or null to clear" }
        },
        routes: [ [ "PATCH", "milestones/:milestone_id" ] ]

      operation "delete_milestone", "Deletes a milestone; its cards and to-do lists stay in the project unassigned.",
        tool: TOOL, covers: %w[ milestones#destroy ], destructive: true,
        params: { milestone_id: id!("The milestone's id") },
        routes: [ [ "DELETE", "milestones/:milestone_id" ] ]
    end
  end
end
