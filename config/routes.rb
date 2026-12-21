Rails.application.routes.draw do
  devise_for :admin_users, ActiveAdmin::Devise.config
  ActiveAdmin.routes(self)

  get "up" => "rails/health#show", as: :rails_health_check
  mount ActionCable.server => "/cable"

  # SEO / marketing feeds (proxied from the storefront domain)
  get "sitemap.xml", to: "api/feeds#sitemap", defaults: { format: :xml }
  get "feeds/google_merchant.xml", to: "api/feeds#google_merchant", defaults: { format: :xml }

  # Payment & courier webhooks keep their original URLs so the gateway/courier
  # dashboards do not need to be reconfigured. The same handlers are also under /api/v1.
  post "api/payments/cashfree_webhook", to: "api/payments#cashfree_webhook"
  post "api/shiprocket/webhook", to: "api/shiprocket_webhooks#receive"

  namespace :api, defaults: { format: :json } do
    scope path: "v1" do
      get "health", to: "health#show"

      # Authentication & session
      post "signup", to: "accounts#signup"
      post "login", to: "auth#login"
      post "refresh", to: "auth#refresh"
      post "logout", to: "auth#logout"
      post "cable_ticket", to: "auth#cable_ticket"
      post "forgot_password", to: "accounts#forgot_password"
      post "otp_confirmation", to: "accounts#otp_confirmation"
      post "reset_user_password", to: "accounts#reset_user_password"
      post "change_password", to: "accounts#change_password"
      post "email_verification", to: "accounts#request_email_verification"
      post "email_verification/confirm", to: "accounts#confirm_email_verification"

      # Profile (the only account endpoints; /accounts/:id duplicates were removed)
      get "profile", to: "accounts#profile"
      patch "profile", to: "accounts#update_profile"
      delete "profile", to: "accounts#destroy_profile"
      get "account/export_data", to: "accounts#export_data"
      post "account/request_deletion", to: "accounts#request_deletion"
      resources :addresses, only: [ :index, :show, :create, :update, :destroy ]

      resources :offers, only: [ :index ], param: :code do
        get :available, on: :collection
        post :apply, on: :member
      end

      resources :products, only: [ :index, :show ] do
        collection do
          get :similar_product
          get :suggestions
          get :facets
        end
        resources :variants, only: [ :index, :show ]
        resources :reviews, only: [ :index, :create ]
      end

      resources :categories, param: :slug, only: [ :index, :show ] do
        resources :subcategories, param: :slug, only: [ :index, :show ]
      end
      get "all_subcategory", to: "subcategories#all_subcategory"

      get "recently_viewed", to: "recently_viewed#index"
      post "recently_viewed", to: "recently_viewed#create"
      delete "recently_viewed", to: "recently_viewed#clear"
      get "recommendations", to: "recommendations#index"

      get "serviceability/check", to: "serviceability#check"

      get "support/metadata", to: "support_tickets#metadata"
      resources :support_tickets, path: "support/tickets", param: :ticket_number, only: [ :index, :show, :create ] do
        member do
          post :reply
          post :reopen
        end
      end

      resources :notifications, only: [ :index, :destroy ] do
        member do
          patch :read, to: "notifications#mark_read"
        end
        collection do
          post :mark_all_read
          get :preferences
          patch :preferences, to: "notifications#update_preferences"
        end
      end

      resources :returns, only: [ :index, :show, :create ], param: :return_number do
        member do
          get :credit_note
        end
      end

      get "marketing/campaigns", to: "marketing#campaigns"
      post "marketing/campaigns/:slug/track_click", to: "marketing#track_click"
      get "marketing/recover_cart/:token", to: "marketing#recover_cart"
      get "config/public", to: "marketing#public_config"
      get "legal_pages/:slug", to: "marketing#legal_page"

      # Cart (REST)
      get "cart", to: "carts#show"
      post "cart/items", to: "carts#create_item"
      patch "cart/items/:id", to: "carts#update_item"
      delete "cart/items/:id", to: "carts#destroy_item"
      post "cart/coupon", to: "carts#apply_coupon"
      delete "cart/coupon", to: "carts#remove_coupon"

      resources :orders, only: [ :index, :show ], param: :order_number do
        collection do
          post :checkout
          post :order_review
          post :send_cod_code
          post :verify_cod_code
          get :status_options
        end
        member do
          patch :cancel
          post :cancel_items
          post :request_return
          get :track
          post :add_notes
          post :retry_payment
          post :reorder
          get :invoice
        end
      end

      post "subscribes", to: "subscribes#create"
      post "subscribes/confirm", to: "subscribes#confirm"
      post "subscribes/unsubscribe", to: "subscribes#unsubscribe"
      post "contact", to: "contacts#create"

      post "payments/cashfree_return", to: "orders#cashfree_return"
      post "payments/cashfree_webhook", to: "payments#cashfree_webhook"
      get "payments/verify_payment/:order_number", to: "payments#verify_payment"
      post "shiprocket/webhook", to: "shiprocket_webhooks#receive"
    end
  end
end
