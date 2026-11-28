# Routes for the views across projects (M7): what is next, my assignments,
# mentions of me and the combined activity feed, plus each project's own feed.
# Drawn from config/routes.rb.
get "next" => "overviews#show", as: :overview
resources :assignments, only: :index
resources :mentions, only: :index
get "activity" => "events#index", as: :activity

resources :projects, only: [] do
  get "activity" => "projects/events#index", as: :activity
end
