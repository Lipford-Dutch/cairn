# Routes for messages and notes (M5). Drawn from config/routes.rb.
resources :projects, only: [] do
  resources :messages, only: %i[ index show new create edit update ] do
    resource :pin, only: %i[ create destroy ], module: :messages
  end
  resources :notes, only: %i[ index show new create edit update ] do
    resource :position, only: :update, module: :notes
  end
end
