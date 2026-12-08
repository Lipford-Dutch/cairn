# The in-app inbox of notifications (v0.2). Drawn from config/routes.rb. A
# notification is found only among the member's own.
get "inbox" => "inbox#index", as: :inbox
post "inbox/read_all" => "inbox#read_all", as: :read_all_inbox
patch "inbox/:id/read" => "inbox#read", as: :read_inbox
