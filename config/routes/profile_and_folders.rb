# Profile pictures and project folders (v0.4.1). Drawn from config/routes.rb.
#   GET    /members/:member_id/avatar     - a member's picture, signed in (AvatarsController)
#   POST   /project-folders               - make a folder
#   PATCH  /project-folders/:id           - rename it
#   DELETE /project-folders/:id           - delete it, keeping its projects
#   PATCH  /projects/:project_id/folder   - put a project in a folder or take it out
get "members/:member_id/avatar" => "avatars#show", as: :member_avatar
delete "profile/avatar" => "profiles#remove_avatar", as: :profile_avatar
# Named home_folders: project_folders is taken by the Docs & Files folders.
resources :project_folders, path: "project-folders", as: :home_folders, only: %i[ create update destroy ]
patch "projects/:project_id/folder" => "project_folders#place", as: :project_placement
