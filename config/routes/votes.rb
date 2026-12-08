# Routes for partnership votes and ballots on cards and messages.
resources :projects, only: [] do
  %i[ cards messages ].each do |items|
    resources items, only: [] do
      resource :vote, only: %i[ create update ] do
        resource :ballot, only: %i[ create update destroy ]
      end
    end
  end
end
