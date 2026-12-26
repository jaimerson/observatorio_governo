require "sidekiq/web"

Rails.application.routes.draw do
  mount Sidekiq::Web => "/sidekiq" if Rails.env.development?

  get "up" => "rails/health#show", as: :rails_health_check

  # Public URLs are in Portuguese; code and routes helpers stay in English.
  resources :deputies, path: "deputados", only: %i[index show] do
    get :suggestions, path: "sugestoes", on: :collection
    # What the statistics on a deputy's page are made of.
    resources :projects, path: "projetos", only: :index, controller: "deputy_projects"
    resources :votes, path: "votos", only: :index, controller: "deputy_votes"
    resources :expenses, path: "gastos", only: :index, controller: "deputy_expenses"
    resources :news, path: "noticias", only: :index, controller: "deputy_news"
    # The assets declared to the electoral court, for the election of the year (the latest one without a year).
    get "bens-declarados(/:ano)", to: "deputy_assets#index", as: :assets, constraints: { ano: /\d{4}/ }
  end

  resources :parties, path: "partidos", only: %i[index show]
  resources :states, path: "estados", only: %i[index show]

  resources :propositions, path: "proposicoes", only: %i[index show] do
    resources :votings, path: "votacoes", only: :show, controller: "proposition_votings"
  end

  # "This story was linked by mistake".
  post "noticias/:news_article_id/avisos", to: "news_reports#create", as: :news_report

  # Policies and cookie consent. Public URLs are in Portuguese.
  get "politica-de-privacidade", to: "legal#privacy", as: :privacy
  get "politica-de-cookies", to: "legal#cookies_policy", as: :cookies_policy
  resource :consent, path: "consentimento", only: :create

  # Accounts.
  get "entrar", to: "logins#new", as: :login
  get "conta", to: "accounts#show", as: :account
  delete "conta", to: "accounts#destroy"
  post "conta/consentimento", to: "accounts#consent", as: :account_consent
  post "sair", to: "accounts#sign_out_session", as: :account_sign_out
  # What is followed travels in the body, filtered from the logs, never in the URL.
  get "novidades", to: "feed#show", as: :feed
  post "seguir", to: "follows#create", as: :follow
  delete "seguir", to: "follows#destroy"
  get "auth/google_oauth2/callback", to: "google_sessions#create"
  get "auth/failure", to: "google_sessions#failure"

  # DEVELOPMENT ONLY: sign in as a sample user.
  post "dev/entrar", to: "dev_sessions#create" if Rails.env.development?

  # Discoverability for search engines: both are generated, never static files.
  get "sitemap.xml", to: "sitemaps#show", defaults: { format: :xml }, as: :sitemap
  get "robots.txt", to: "robots#show", defaults: { format: :text }, as: :robots

  # Error pages (config.exceptions_app = routes): see ErrorsController.
  match "/:code", to: "errors#show", via: :all, constraints: { code: /400|404|406|422|500/ }, as: :error

  root "home#show"
end
