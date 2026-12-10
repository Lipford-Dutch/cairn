# Integrations and sharing (v0.4). Drawn from config/routes.rb.
#
# Under a project, so the project isolation test walks them: the project's
# Integrations page (its GitHub repository and secret, and its outbound
# webhooks), linking a card to a GitHub pull request or issue, making and
# revoking public share links, and making someone a client.
resources :projects, only: [] do
  resources :webhooks, only: %i[ index create update destroy ] do
    post :rotate, on: :member
    post :ping, on: :member
    resources :deliveries, only: :index, controller: "webhook_deliveries" do
      post :replay, on: :member
    end
  end
  resource :github, only: :update, controller: "github_settings", as: :github_settings do
    post :rotate
  end
  resources :cards, only: [] do
    resources :github_links, only: %i[ create destroy ]
  end
  resources :share_links, only: %i[ create destroy ]
  resource :client_visibility, only: :update, path: "visibility"
  patch "memberships/:id/role" => "projects/memberships#update", as: :membership_role
end

# Public endpoints, outside any session. GitHub's webhook is checked by its
# signature with the project's secret; a share link by its secret token.
post "webhooks/github/:project_id" => "webhooks/github#create", as: :github_webhook
get "s/:token" => "share_links#show", as: :share, constraints: { token: /[A-Za-z0-9_]+/ }
