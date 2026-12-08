# Routes for groups inside a to-do list (v0.3). Drawn from config/routes.rb.
# Nested under the project, so the isolation test walks them.
resources :projects, only: [] do
  resources :todo_lists, only: [] do
    resources :todo_groups, path: "groups", only: %i[ create update destroy ] do
      resource :position, only: :update, module: :todo_groups
    end
  end
end
