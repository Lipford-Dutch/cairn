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

# The chips on a project's header for its linked records, loaded after the page.
resources :projects, only: [] do
  get "linked_records" => "projects/linked_records#show", as: :linked_records
end

# The owner's Connected apps screen.
scope "/admin", module: :admin do
  resources :connected_apps, only: %i[ index destroy ] do
    collection do
      post :pairing_code
      post :connect
    end
    member do
      post :pause
      post :resume
      post :disconnect
      post :forget
    end
  end
end
