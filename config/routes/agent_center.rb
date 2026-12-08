# Agent Command Center & live execution telemetry (v0.4). Drawn from config/routes.rb.
resources :projects, only: [] do
  resources :columns, only: [] do
    resource :automation, only: %i[ edit update destroy ], module: :columns
  end

  post "work_requests/rerun" => "projects/work_requests#rerun", as: :work_requests_rerun
end

namespace :api, defaults: { format: :json } do
  scope "connector", module: :connector, as: :connector, format: false, constraints: { id: /[0-9]{1,18}/ } do
    post "work/:id/progress" => "work#progress", as: :work_progress
  end
end
