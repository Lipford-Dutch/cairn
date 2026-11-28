# Starting agent work (M9). Drawn from config/routes.rb. People make their
# connector tokens and choose who else may start each of their agents on
# their profile; whoever asked cancels a request from its item. A person's
# connector calls /api/connector with its token (docs/CONNECTOR-API.md).
resources :connector_tokens, only: %i[ create destroy ]
resources :agents, only: [] do
  resources :starters, only: %i[ create destroy ], module: :agents
end
resources :work_requests, only: [] do
  resource :cancellation, only: :create, module: :work_requests
end

namespace :api, defaults: { format: :json } do
  scope "connector", module: :connector, as: :connector do
    get "work" => "work#take", as: :work_queue
    get "work/:id" => "work#show", as: :work
    post "work/:id/started" => "work#started", as: :work_started
    post "work/:id/finished" => "work#finished", as: :work_finished
  end
end
