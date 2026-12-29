# Starting agent work (M9). Drawn from config/routes.rb. People make their
# connector tokens and choose who else may start each of their agents on
# their profile; whoever may start an agent starts it from an item it is
# assigned to, and whoever asked (or the agent's owner) cancels a request there. A person's
# connector calls /api/connector with its token (docs/CONNECTOR-API.md).
resources :connector_tokens, only: %i[ create destroy ]
resources :agents, only: [] do
  resources :starters, only: %i[ create destroy ], module: :agents
end
resources :work_requests, only: :create do
  resource :cancellation, only: :create, module: :work_requests
end

namespace :api, defaults: { format: :json } do
  # Ids are digits only and there is no format suffix, so /work/1.0 is not found.
  scope "connector", module: :connector, as: :connector, format: false, constraints: { id: /[0-9]{1,18}/ } do
    get "work" => "work#take", as: :work_queue
    get "work/:id" => "work#show", as: :work
    post "work/:id/started" => "work#started", as: :work_started
    post "work/:id/progress" => "work#progress", as: :work_progress
    post "work/:id/finished" => "work#finished", as: :work_finished
    post "work/:id/declined" => "work#declined", as: :work_declined
  end
end
