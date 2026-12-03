Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  # The web app manifest, with the app icons in public/.
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest

  root "home#show"
end
