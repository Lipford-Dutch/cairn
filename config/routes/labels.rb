# Routes for project card labels and attaching or detaching them on cards.
resources :projects, only: [] do
  resources :labels, only: %i[ index create update destroy ]
  resources :cards, only: [] do
    resources :labels, only: %i[ create destroy ], controller: "card_labels"
  end
end
