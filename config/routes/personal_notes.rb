# The private scratchpad (v0.2), at /my/notes. Drawn from config/routes.rb.
# Notes are found only among the member's own; promoting one into a project
# asks Access whether they may change it.
resources :personal_notes, path: "my/notes" do
  post :promote, on: :member
end
