# 30-day soft-delete Trash Bin, Owner Ops & Backup Dashboard, and Basecamp Importer (v0.4).
resources :projects, only: [] do
  get "trash" => "trash#index", as: :trash
  post "trash/:kind/:id" => "trash#create", as: :trash_item
  patch "trash/:kind/:id/restore" => "trash#restore", as: :restore_trash_item
  delete "trash/:kind/:id" => "trash#destroy", as: :purge_trash_item
end

scope "/admin", module: :admin do
  get "/" => "dashboards#show", as: :admin
  post "search_rebuild" => "dashboards#search_rebuild", as: :admin_search_rebuild
  post "backup" => "dashboards#backup", as: :admin_backup
  get "import" => "imports#new", as: :admin_import
  post "import" => "imports#create"
end
