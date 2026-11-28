# Routes for to-do lists and to-dos (M4). Drawn from config/routes.rb. Every
# route names its project, so the isolation test walks them all.
resources :projects, only: [] do
  get "todo_lists/archived" => "archived_todo_lists#index", as: :archived_todo_lists
  resources :todo_lists, except: :destroy do
    scope module: :todo_lists do
      resource :archive, only: %i[ create destroy ]
      resource :position, only: :update
    end
    resources :todos, only: :create
  end

  resources :todos, only: %i[ show edit update ] do
    scope module: :todos do
      resource :completion, only: %i[ create destroy ]
      resource :position, only: :update
    end
  end
end
