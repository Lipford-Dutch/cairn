# Optional project milestones (v0.5). Drawn from config/routes.rb.
resources :projects, only: [] do
  resources :milestones
end
