# Search (M11). Drawn from config/routes.rb. It names no project: Search finds
# only what the member signed in can see (test/controllers/searches_controller_test.rb).
get "search" => "searches#show", as: :search
