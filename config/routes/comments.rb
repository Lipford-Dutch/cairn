# Routes for comments (M6). Drawn from config/routes.rb. Every route names its
# project, so the project isolation test walks them; those naming a message
# or note are walked by the drafts test too.
resources :projects, only: [] do
  %i[ cards todos messages notes project_files project_links ].each do |items|
    resources items, only: [] do
      resources :comments, only: :create
    end
  end
  resources :comments, only: %i[ edit update destroy ]
end
