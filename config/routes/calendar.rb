# Routes for the Schedule / Calendar tool (v0.3). Drawn from config/routes.rb.
resource :calendar, only: :show

scope "/calendar" do
  resources :feeds, controller: "calendar_feeds", as: :calendar_feeds, only: %i[ create destroy ]
  get "feeds/:token.ics" => "calendar_feeds#show", as: :calendar_feed_ics,
    defaults: { format: :ics }, constraints: { token: /[A-Za-z0-9_]+/ }
end

resources :projects, only: [] do
  resource :calendar, only: :show, module: :projects
  resources :events, controller: "calendar_events", as: :calendar_events do
    resources :comments, only: :create
    resource :reaction, only: %i[ create destroy ]
  end
end
