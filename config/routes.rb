Rails.application.routes.draw do
  devise_for :admin_users, ActiveAdmin::Devise.config
  ActiveAdmin.routes(self)

  get "up" => "rails/health#show", as: :rails_health_check
  mount ActionCable.server => "/cable"

  namespace :api do
    get "health", to: "health#show"

    post "signup", to: "accounts#signup"
    post "login", to: "auth#login"
    post "refresh", to: "auth#refresh"
    post "logout", to: "auth#logout"
    post "forgot_password", to: "accounts#forgot_password"
    post "otp_confirmation", to: "accounts#otp_confirmation"
    post "reset_user_password", to: "accounts#reset_user_password"
    post "change_password", to: "accounts#change_password"

    get "profile", to: "accounts#profile"
    patch "profile", to: "accounts#update_profile"
    delete "profile", to: "accounts#destroy_profile"
    get "account/export_data", to: "accounts#export_data"
    post "account/request_deletion", to: "accounts#request_deletion"
    resources :addresses, only: [:index, :show, :create, :update, :destroy]

    resources :accounts, only: [:show, :update, :destroy] do
      resources :addresses, only: [:index, :show, :create, :update, :destroy]
    end

    resources :offers, only: [:index], param: :code do
      get :available, on: :collection
      post :apply, on: :member
    end

    resources :products, only: [:index, :show] do
      collection do
        get :similar_product
        get :suggestions
        get :facets
      end
      resources :variants, only: [:index, :show]
      resources :reviews, only: [:index, :create]
    end

    resources :categories, param: :slug, only: [:index, :show] do
      resources :subcategories, param: :slug, only: [:index, :show]
    end
    get "/all_subcategory", to: "subcategories#all_subcategory"

    # Recently Viewed & Smart Recommendations
    get "recently_viewed", to: "recently_viewed#index"
    post "recently_viewed", to: "recently_viewed#create"
    delete "recently_viewed", to: "recently_viewed#clear"
    get "recommendations", to: "recommendations#index"

    # Pincode Serviceability & Estimated Delivery
    get "serviceability/check", to: "serviceability#check"

    # Customer Support & Ticket System
    get "support/tickets/metadata", to: "support_tickets#metadata"
    get "support/metadata", to: "support_tickets#metadata"
    resources :support_tickets, path: "support/tickets", only: [:index, :show, :create] do
      member do
        post :reply
        post :reopen
      end
    end

    # Notification Center & Preferences
    resources :notifications, only: [:index, :destroy] do
      member do
        patch :read, to: "notifications#mark_read"
      end
      collection do
        post :mark_all_read
        get :preferences
        patch :preferences, to: "notifications#update_preferences"
      end
    end

    # Returns & Credit Notes
    resources :returns, only: [:index, :show, :create] do
      member do
        get :credit_note
      end
    end

    # Marketing, Public Business Config & Legal Pages
    get "marketing/campaigns", to: "marketing#campaigns"
    post "marketing/campaigns/:slug/track_click", to: "marketing#track_click"
    get "marketing/recover_cart/:token", to: "marketing#recover_cart"
    get "config/public", to: "marketing#public_config"
    get "legal_pages/:slug", to: "marketing#legal_page"

    get "/cart", to: "carts#current_cart"
    post "/cart/add_item", to: "carts#add_item"
    patch "/cart/update_item", to: "carts#update_item"
    delete "/cart/remove_item", to: "carts#remove_item"

    resources :orders, only: [:index, :show] do
      collection do
        post :checkout
        post :order_review
        get :status_options
      end
      member do
        patch :cancel
        post :cancel_items
        patch :request_return
        get :track
        post :add_notes
        post :retry_payment
        post :reorder
        get :invoice
      end
    end

    resources :subscribes, only: [:create]
    post "contact", to: "contacts#create"

    post "payments/cashfree_return", to: "orders#cashfree_return"
    post "payments/cashfree_webhook", to: "payments#cashfree_webhook"
    resources :payments, only: [] do
      get "verify_payment/:id", to: "payments#verify_payment", on: :collection
    end
    post "shiprocket/webhook", to: "shiprocket_webhooks#receive"
  end
end
