# Routes for Automatic Check-ins (v0.3): project web UI, answer comments and
# reactions, and the agent HTTP API. Drawn from config/routes.rb.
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

namespace :api, defaults: { format: :json } do
  resources :projects, only: [] do
    resources :check_ins, only: :index
  end
  resources :check_ins, only: [] do
    post :answers, on: :member, action: :create_answer
  end
end
