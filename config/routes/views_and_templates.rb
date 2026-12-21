# Routes for v0.4 planning and knowledge tools: the hill chart, Markdown
# export and project templates. Drawn from config/routes.rb. Every route names
# its project, so the project isolation test walks them all. (Board Table and
# Calendar views are the board's own page with ?view=table or ?view=calendar.)
resources :projects, only: [] do
  resource :hill_chart, only: %i[ show create update destroy ]
  get "export/:kind/:id" => "markdown_exports#show", as: :markdown_export, defaults: { format: :md }
  resource :template, only: %i[ create destroy ], module: :projects
end
