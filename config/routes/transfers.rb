# Moving or duplicating a card or a to-do, to another board, list or project
# (v0.3). Drawn from config/routes.rb. The source names its project; the
# destination is checked again in the model.
resources :projects, only: [] do
  resources :cards, only: [] do
    resource :transfer, only: %i[ new create ], module: :cards
  end
  resources :todos, only: [] do
    resource :transfer, only: %i[ new create ], module: :todos
  end
end
