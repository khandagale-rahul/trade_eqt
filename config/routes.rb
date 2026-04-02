require "sidekiq/web"
require "sidekiq/cron/web"
require "sidekiq_unique_jobs/web"

Rails.application.routes.draw do
  mount Sidekiq::Web => "/sidekiq", constraints: SidekiqAdminConstraint.new
  mount RailsPerformance::Engine, at: "rails/performance", constraints: SidekiqAdminConstraint.new if defined?(RailsPerformance)

  resource :session

  get  "auth/:provider/callback", to: "oauth_callbacks#create"
  post "auth/:provider/callback", to: "oauth_callbacks#create"
  get  "auth/failure", to: "oauth_callbacks#failure"

  resource :settings, only: [ :show, :update ] do
    post :connect_telegram, on: :member
    delete :disconnect_telegram, on: :member
    get :connect_google, on: :member
    delete :disconnect_google, on: :member
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  resources :api_configurations, except: [ :index, :show ]
  resources :instruments, only: [ :index, :show ] do
    member { get :chart }
    resources :historical_candles
  end
  resources :screeners, except: [ :show ]
  resources :strategies do
    collection do
      post :validate_rule
    end
    member do
      patch :deploy
      patch :deactivate
      get :todays_execution
      get :instruments
    end
  end
  resources :orders, only: [ :index ] do
    member { get :log }
  end
  resources :notifications, only: [ :index, :show ]

  resources :backtests do
    member do
      post :rerun
    end
    collection do
      post :validate_rule
    end

    resources :trades, only: [ :index ], module: :backtests
  end

  namespace :admin do
    resources :api_configurations, except: [ :index, :show ]
    resources :plans, except: [ :show, :destroy ]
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
    resources :exception_logs, only: [ :index, :show ]
    resources :logs, only: [ :index, :show ] do
      member do
        get :download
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
    resources :analytics, only: [ :index ]
  end

  scope module: :public do
    resource :explore_screener, only: [ :show ] do
      post :show, on: :member
      post :validate_rule, on: :member
    end

    resources :registrations, only: [ :new, :create ] do
      collection do
        get :verify
        post :resend_verification
      end
    end

    resources :passwords, param: :token, only: [ :new, :create, :edit, :update ]
  end

  post "ai_assist/generate_prompt", to: "ai_assist#generate_prompt", as: :ai_assist_generate_prompt

  namespace :docs do
    get "indicators", to: "indicators#index", as: :indicators
  end

  namespace :zerodha do
    post "oauth/authorize/:id", to: "oauth#authorize", as: "oauth_authorize"
    get "oauth/callback", to: "oauth#callback", as: "oauth_callback"
    post "postback/:user_public_uid", to: "postback#receive", as: "postback"
  end

  namespace :telegram do
    post "webhook/:secret", to: "webhook#receive", as: "webhook"
  end

  get "dashboard", to: "dashboard#index", as: :dashboard
  get "trading_calendar", to: "trading_days#calendar", as: :trading_calendar
  get "pricing", to: "public/home#pricing", as: :pricing
  root "public/home#index"
end
