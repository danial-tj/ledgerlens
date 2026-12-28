Rails.application.routes.draw do
  get "up" => "rails/health#show"
  root "desk#show"
  get "audit", to: "desk#audit"
  get "history", to: "desk#history"
  get "lab", to: "desk#lab"
  get "lab/feedback", to: "desk#feedback", as: :model_feedback

  get "invoices", to: "desk#invoices"
  resources :invoices, only: [:create, :update] do
    get :download, on: :member
    post :retry_export, on: :member
  end

  if Rails.env.local?
    get "imports", to: "desk#imports"
    post "imports", to: "demo#import_activities"
    post "clio/sample", to: "clio#sample"
    post "clio/authorize", to: "clio#authorize"
    get "clio/callback", to: "clio#callback"
    post "clio/sync", to: "clio#sync"
    post "clio/disconnect", to: "clio#disconnect"
    post "clio/events/:callback_key", to: "clio_events#create", constraints: { callback_key: /[0-9a-f]{64}/ }
    post "demo/identity", to: "demo#identity"
    post "demo/sample", to: "demo#sample"
    post "demo/shifted", to: "demo#shifted"
    post "demo/restart", to: "demo#restart"
  end

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      get "account", to: "accounts#show"
      resources :time_entries, only: :create
      get "matters/:id/draft", to: "drafts#show"
      post "reviews/:id/decision", to: "decisions#create"
      post "suggestions/decision", to: "decisions#suggested"
    end
  end
end
