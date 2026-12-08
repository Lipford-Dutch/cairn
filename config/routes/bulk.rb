# One change to many cards on a board, or many to-dos on a list (v0.3). Drawn
# from config/routes.rb.
resources :projects, only: [] do
  resources :boards, only: [] do
    resource :bulk, only: :create, controller: "cards/bulk", as: :cards_bulk, path: "cards/bulk"
  end
  resources :todo_lists, only: [] do
    resource :bulk, only: :create, controller: "todos/bulk", as: :todos_bulk, path: "todos/bulk"
  end
end
