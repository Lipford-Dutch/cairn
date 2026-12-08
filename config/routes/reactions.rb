# Routes for lightweight reactions (boosts) on cards, messages, notes, and comments.
resources :projects, only: [] do
  %i[ cards messages notes comments ].each do |items|
    resources items, only: [] do
      resource :reaction, only: %i[ create destroy ]
    end
  end
end
