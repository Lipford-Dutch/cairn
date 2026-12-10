# Routes for agents (M8). Drawn from config/routes.rb. People manage their
# agents on their profile; agents call /api and /mcp with a bearer token
# (docs/AGENTS-API.md). The API's shallow routes find every record through
# the agent's Access, and test/integration/api_isolation_test.rb covers them.
resources :agents, only: %i[ create destroy ] do
  post :rotate, on: :member
end

namespace :api, defaults: { format: :json } do
  resources :projects, only: %i[ index show ]
  resources :boards, only: [] do
    resources :cards, only: :create
  end
  resources :cards, only: %i[ show update ] do
    resources :steps, only: :create
  end
  resources :steps, only: :update
  resources :todo_lists, only: :show do
    resources :todos, only: :create
  end
  resources :todos, only: %i[ show update ]
  get "messages/:id" => "writings#show", defaults: { type: "message" }, as: :message
  get "notes/:id" => "writings#show", defaults: { type: "note" }, as: :note
  %w[ card todo message note ].each do |type|
    post "#{type}s/:item_id/comments" => "comments#create", defaults: { type: type }, as: "#{type}_comments"
  end
  resources :assignments, only: :index
  get "search" => "searches#show"
end

match "mcp" => "mcp#handle", via: %i[ get post delete ]
