Rails.application.routes.draw do
  # Accounts (M1). There is no open sign-up: people join through an invitation.
  resource :session, only: %i[ new create show destroy ]
  resource :first_run, path: "setup", only: %i[ new create ]
  get "join/:token" => "joins#new", as: :join
  post "join/:token" => "joins#create"
  resource :profile, only: %i[ show update ] do
    patch :email
  end
  resource :password, only: :update
  resources :password_resets, only: %i[ new create edit update ], param: :token
  resources :members, only: %i[ index edit update destroy ] do
    patch :restore, on: :member
    # Handing over ownership to this person.
    patch :ownership, on: :member
  end
  resources :invitations, only: %i[ create destroy ]

  # Projects (M2).
  get "projects/archived" => "archived_projects#index", as: :archived_projects
  resources :projects, except: :destroy do
    scope module: :projects do
      resource :archive, only: %i[ create destroy ]
      resource :pin, only: %i[ create destroy ]
      resources :memberships, only: %i[ create destroy ]
      # "View as client" in this browser, and back.
      resource :client_view, only: %i[ create destroy ]
    end
    # The project's People tab: its members, and adding and removing them.
    get "people" => "projects/memberships#index", as: :people
  end

  # A project's tools, one routes file each, so they are built side by side
  # without touching this file: config/routes/boards.rb (M3),
  # config/routes/todo_lists.rb (M4) and config/routes/messages.rb (M5).
  draw :boards
  draw :todo_lists
  draw :milestones
  draw :messages
  draw :check_ins
  # Docs & Files (v0.3): folders, files, links and a note's history.
  draw :vault

  # Comments on any of them, and the files in formatted text (M6).
  draw :comments
  draw :files

  # Collaboration: votes, reactions, card labels and per-item subscriptions.
  draw :votes
  draw :reactions
  draw :labels
  draw :subscriptions

  # What is next, assignments, mentions and activity across projects (M7).
  draw :overview

  # Search across every project you are on (M11).
  draw :search

  # Link v1: pairing with other apps, previews and signed events (v0.6).
  # Before the HTTP API, whose POST /api/projects a Link token takes over.
  draw :link

  # Agents as members, the HTTP API and the MCP endpoint (M8).
  draw :agents

  # Work requests and the connector API (M9).
  draw :work

  # The installed web app, and push and email notifications (M10).
  draw :notifications

  # Navigation and personal tools (v0.2): the command palette, bookmarks, the
  # in-app inbox and the private scratchpad.
  draw :command_palette
  draw :bookmarks
  draw :inbox
  draw :personal_notes

  # Schedule / Calendar tool (v0.3): global & project calendars, events, and .ics feeds.
  draw :calendar

  # Task and board workflow (v0.3): to-do groups, moving and duplicating
  # across boards, lists and projects, and bulk changes.
  draw :todo_groups
  draw :transfers
  draw :bulk

  # Agent Command Center & live execution telemetry (v0.4).
  draw :agent_center

  # Planning and knowledge (v0.4): the hill chart, Markdown export and
  # project templates.
  draw :views_and_templates

  # Integrations and sharing (v0.4): GitHub links and webhook sync, outbound
  # webhooks, client access and public share links.
  draw :integrations

  # Profile pictures and project folders (v0.4.1).
  draw :profile_and_folders

  # Operations and trash bin (v0.4): 30-day trash, owner ops dashboard and Basecamp import.
  draw :ops_and_trash

  # Unmatched /api/* paths return clean JSON 404 instead of HTML error pages.
  namespace :api, defaults: { format: :json } do
    match "*unmatched", to: "errors#not_found", via: :all
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "projects#index"
end
