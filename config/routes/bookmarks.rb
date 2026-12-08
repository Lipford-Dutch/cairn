# Bookmarks (v0.2): a member's own shortlist across projects. Drawn from
# config/routes.rb. A bookmark is found only among the member's own, and made
# only on what Access lets them see.
resources :bookmarks, only: %i[ index create destroy ]
