# Routes for agents (M8) and tokens (v0.5). Drawn from config/routes.rb. People
# manage their agents, connectors and tokens at /agents (/connect was the old
# address of the tokens); programs call /api and /mcp with a bearer token
# (docs/AGENTS-API.md). The API's shallow routes find every record through
# the agent's Access, and test/integration/api_isolation_test.rb covers them.
resources :agents, only: %i[ index create update destroy ] do
  post :rotate, on: :member
end

get "connect" => redirect("/agents#access-tokens"), as: :connect
resources :access_tokens, only: %i[ create destroy ] do
  post :rotate, on: :member
end

# The HTTP API: a route for each operation that has one (Cairn::Operations).
namespace :api, defaults: { format: :json } do
  Cairn::Operations.all.each do |operation|
    operation.routes.each do |route|
      match route.path => "operations#run", via: route.verb.downcase.to_sym, as: nil,
        defaults: { cairn_operation: operation.name, **route.defaults }
    end
  end
  get "files/:id/download" => "downloads#show", as: :file_download

  scope format: false do
    get "openapi.json" => "guides#openapi", as: :openapi
    get "SKILL.md" => "guides#skill", as: :skill
    get "projects/:project_id/SKILL.md" => "guides#skill", as: :project_skill
  end
end

# For any program that asks what this is (Cairn::Discovery).
get "llms.txt" => "discovery#llms", format: false
get ".well-known/cairn.json" => "discovery#cairn", format: false

match "mcp" => "mcp#handle", via: %i[ get post delete ]
