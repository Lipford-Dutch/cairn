# Routes for stored files (M6). Drawn from config/routes.rb. Active Storage's
# own routes are off (config/application.rb), so a signed id alone reaches
# nothing. These keep the names Action Text's editor looks for, so it uploads
# to and links through Cairn's own controllers:
#   rails_direct_uploads     - start an upload, signed in (UploadsController)
#   update_rails_disk_service - send the bytes, with the token that start gave
#   rails_service_blob       - fetch a file, after Access#see_file? (FilesController)
post "uploads" => "uploads#create", as: :rails_direct_uploads
put "rails/active_storage/disk/:encoded_token" => "active_storage/disk#update", as: :update_rails_disk_service
get "files/:signed_id/*filename" => "files#show", as: :rails_service_blob, format: false
