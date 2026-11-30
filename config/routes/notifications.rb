# The installed web app and notifications (M10). Drawn from config/routes.rb.
# The manifest and service worker are Rails' own PWA views
# (app/views/pwa/), served to anyone so a browser can install Cairn.
get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

scope "settings" do
  resource :notification_settings, path: "notifications", only: %i[ show update ]
  scope "notifications", as: "notification" do
    resources :devices, controller: "push_subscriptions", only: %i[ create destroy ]
    resource :test, controller: "notification_tests", only: :create
  end
end
