# Routes for boards, columns, cards and steps (M3). Drawn from config/routes.rb.
# Everything nests under its project, so the project isolation test covers it.
resources :projects, only: [] do
  resources :boards, only: %i[ index new create show edit update ] do
    resources :columns, only: :create, module: :boards
    resource :archive, only: %i[ create destroy ], module: :boards
  end

  resources :columns, only: %i[ update destroy ] do
    scope module: :columns do
      resource :position, only: :update
      resources :cards, only: :create
    end
  end

  resources :cards, only: %i[ show edit update ] do
    scope module: :cards do
      resource :placement, only: :update
      resource :archive, only: %i[ create destroy ]
      resources :steps, only: :create
      resources :blockers, only: %i[ index create destroy ]
    end
  end

  resources :steps, only: %i[ update destroy ] do
    scope module: :steps do
      resource :completion, only: %i[ create destroy ]
      resource :position, only: :update
    end
  end
end
