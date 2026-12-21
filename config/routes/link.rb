# Link v1 (docs/LINK.md), drawn from config/routes.rb before the HTTP API so
# its paths come first. The discovery document says nothing about who or what
# is here; the rest is for paired apps, with their connection token.
get ".well-known/lipford-dutch.json" => "discovery#link", format: false, as: :link_discovery

scope "api/link/v1", module: "api/link_v1", as: "link_v1", defaults: { format: :json } do
  post "pair" => "pairings#create", as: :pair
  get "connection" => "connections#show", as: :connection
  delete "connection" => "connections#destroy"
  post "previews" => "previews#create", as: :previews
  get "events" => "events#index", as: :events
  post "events" => "events#create"
  match "*unmatched", to: "errors#not_found", via: :all
end

# A connected CRM starts a project from a won deal on Cairn's own route
# (SPEC §11.2), with its Link token rather than an agent's or a person's.
post "api/projects" => "api/link_v1/projects#create", defaults: { format: :json }, as: :link_project_start,
  constraints: ->(request) { request.authorization.to_s.match?(/\ABearer[ \t]+ldlink_/i) }

# A connected chat sends a card or to-do with "Send to Cairn…" (SPEC §12.3),
# with its Link token; no person's or agent's API route answers here.
post "api/projects/:project_id/items" => "api/link_v1/items#create", defaults: { format: :json }, as: :link_item_create,
  constraints: ->(request) { request.authorization.to_s.match?(/\ABearer[ \t]+ldlink_/i) }

# The chips on a project's header (and a card's or to-do's page) for its
# linked records, loaded after the page; and a team member linking a project
# to a room in a connected chat, or unlinking it.
resources :projects, only: [] do
  get "linked_records" => "projects/linked_records#show", as: :linked_records
  post "linked_records" => "projects/linked_records#create"
  delete "linked_records/:id" => "projects/linked_records#destroy", as: :linked_record
  # A link the connected app made, accepted or declined by the project's team.
  post "linked_records/:linked_record_id/acceptance" => "link/acceptances#create", as: :linked_record_acceptance
  delete "linked_records/:linked_record_id/acceptance" => "link/acceptances#destroy"
end

# The owner's Connected apps screen.
scope "/admin", module: :admin do
  resources :connected_apps, only: %i[ index edit update destroy ] do
    collection do
      post :pairing_code
      post :connect
      post :resume_restored
    end
    member do
      post :pause
      post :resume
      post :disconnect
      post :forget
    end
  end
end
