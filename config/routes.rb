require "sidekiq/web"
require "sidekiq/cron/web"
require "sidekiq_unique_jobs/web"

Rails.application.routes.draw do
  mount Sidekiq::Web => "/sidekiq", constraints: SidekiqAdminConstraint.new
  mount RailsPerformance::Engine, at: "rails/performance", constraints: SidekiqAdminConstraint.new if defined?(RailsPerformance)

  resource :session
  resources :passwords, param: :token
  resources :registrations, only: [ :new, :create ] do
    collection do
      get :verify
      post :resend_verification
    end
  end
  resource :settings, only: [ :show, :update ] do
    post :connect_telegram, on: :member
    delete :disconnect_telegram, on: :member
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  resources :api_configurations
  resources :instruments, only: [ :index, :show ] do
    member { get :chart }
    resources :historical_candles
  end
  resources :screeners do
    member do
      get :scan
    end
  end
  resources :strategies do
    collection do
      post :validate_rule
    end
    member do
      patch :deploy
      patch :deactivate
      get :todays_execution
    end
  end
  resources :backtests, only: [ :index, :new, :create, :show, :destroy ] do
    collection do
      post :validate_rule
    end
  end
  resources :orders, only: [ :index ]
  resources :notifications

  namespace :admin do
    resources :users, except: [ :show, :destroy ] do
      member do
        patch :deactivate
        patch :activate
      end
    end
    resource :setting, only: [ :show ]
    namespace :settings do
      resource :telegram, only: [] do
        get :webhook_info
        post :set_webhook
        delete :delete_webhook
      end
    end
    resources :api_logs, only: [ :index, :show ]
    resources :logs, only: [ :index, :show ] do
      member do
        get :download
        get :tail
      end
    end
    resources :reports, only: [] do
      collection do
        get :missing_candles
        get :candle_cache
      end
    end
    resources :trading_days do
      collection do
        get :calendar
        post :toggle
      end
      member do
        patch :toggle_exception
      end
    end
  end

  namespace :docs do
    get "indicators", to: "indicators#index", as: :indicators
  end

  namespace :zerodha do
    post "oauth/authorize/:id", to: "oauth#authorize", as: "oauth_authorize"
    get "oauth/callback", to: "oauth#callback", as: "oauth_callback"
    post "postback/:user_id/:api_config_id", to: "postback#receive", as: "postback"
  end

  namespace :telegram do
    post "webhook/:secret", to: "webhook#receive", as: "webhook"
  end

  get "dashboard", to: "dashboard#index", as: :dashboard
  get "pricing", to: "home#pricing", as: :pricing
  root "home#index"
end
