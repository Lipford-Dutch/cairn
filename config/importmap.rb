# Pin npm packages by running ./bin/importmap

pin "application"
pin "confirm"
pin "password_forms"
pin "signed_in"
pin "kept_page"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
pin "lexxy", to: "lexxy.min.js" # from the lexxy gem: the formatted-text editor (docs/PLAN.md section 4)
pin "@rails/activestorage", to: "activestorage.esm.js" # Lexxy's direct uploads to /uploads
pin "sortablejs" # @1.15.6, vendored: drag and drop on boards (docs/PLAN.md section 4)
