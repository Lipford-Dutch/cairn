# Routes for per-item subscribe and mute toggles.
resources :projects, only: [] do
  resource :subscriptions, only: :update
end
