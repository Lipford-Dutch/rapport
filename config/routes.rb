Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest

  get "setup" => "setup#new", as: :setup
  post "setup" => "setup#create"

  resource :session, only: %i[ new create destroy ]

  resources :users, only: %i[ index create ] do
    member do
      patch :reset_password
      patch :deactivate
      patch :reactivate
    end
  end

  resources :contacts, except: :destroy do
    member do
      patch :archive
      patch :restore
    end
  end

  resources :companies, except: :destroy do
    member do
      patch :archive
      patch :restore
    end
  end

  root "contacts#index"
end
