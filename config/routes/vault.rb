# Routes for Docs & Files (v0.3). Drawn from config/routes.rb. Every route
# names its project, so the project isolation test walks them. Files are
# fetched through /files/... (config/routes/files.rb) like every stored file;
# Active Storage's own routes stay off. Docs are notes, at /notes as before;
# their history is under the note.
resources :projects, only: [] do
  get "docs" => "vault#show", as: :vault
  patch "docs/order" => "vault#reorder", as: :vault_order
  patch "docs/move" => "vault#move", as: :vault_move
  resources :folders, path: "docs/folders", only: %i[ show new create edit update destroy ]
  resources :project_files, path: "docs/files", only: %i[ show new create edit update destroy ]
  resources :project_links, path: "docs/links", only: %i[ show new create edit update destroy ]
  resources :notes, only: [] do
    resources :revisions, only: %i[ index show ], controller: "note_revisions" do
      post :restore, on: :member
    end
  end
end
