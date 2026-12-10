# Routes for Automatic Check-ins (v0.3): project web UI, and answer comments
# and reactions. Drawn from config/routes.rb.
resources :projects, only: [] do
  resources :check_ins do
    member do
      post :pause
      delete :pause, action: :resume
    end
    resources :answers, controller: "check_in_answers", only: %i[ create edit update destroy ]
  end

  resources :check_in_answers, only: [] do
    resources :comments, only: :create
    resource :reaction, only: %i[ create destroy ]
  end
end
