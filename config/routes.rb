require "sidekiq/web"

Rails.application.routes.draw do
  mount Sidekiq::Web => "/sidekiq" if Rails.env.development?

  get "up" => "rails/health#show", as: :rails_health_check

  # Public URLs are in Portuguese; code and routes helpers stay in English.
  resources :deputies, path: "deputados", only: %i[index show] do
    get :suggestions, path: "sugestoes", on: :collection
  end

  root "deputies#index"
end
