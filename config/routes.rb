Rails.application.routes.draw do
  # Accounts (M1). There is no open sign-up: people join through an invitation.
  resource :session, only: %i[ new create destroy ]
  resource :first_run, path: "setup", only: %i[ new create ]
  get "join/:token" => "joins#new", as: :join
  post "join/:token" => "joins#create"
  resource :profile, only: %i[ show update ]
  resource :password, only: :update
  resources :members, only: %i[ index destroy ]
  resources :invitations, only: %i[ create destroy ]

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"
end
