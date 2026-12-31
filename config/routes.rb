Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest

  get "setup" => "setup#new", as: :setup
  post "setup" => "setup#create"

  resource :session, only: %i[ new create destroy ] do
    get :check
  end

  resources :users, only: %i[ index create ] do
    member do
      patch :reset_password
      patch :promote
      patch :demote
      patch :deactivate
      patch :reactivate
    end
  end

  # The signed-in member's own password and signed-in browsers.
  resource :account, only: :show do
    patch :password, action: :update_password
    delete :other_sessions, action: :sign_out_others
  end

  resources :custom_fields, only: %i[ index create edit update ] do
    member do
      patch :move_up
      patch :move_down
      patch :retire
      patch :restore
    end
  end

  resources :packs, only: :index do
    collection do
      post :install
    end
  end

  # Pipelines and their stages. One form saves every stage of a pipeline (and
  # moves or hides one, by the button pressed), so no edit is lost to another.
  # A pipeline made here belongs to no pack; its name changes, its key never does.
  resources :pipelines, only: %i[ index create update ] do
    member do
      patch :archive
      patch :restore
      patch :make_primary
    end
    resources :stages, only: :create
  end

  # Owner-only workspace settings: the currency amounts are written in.
  resource :general_settings, path: "settings/general", only: %i[ show update ]

  resources :saved_views, only: %i[ new create edit update destroy ] do
    member do
      post :duplicate
    end
  end
  resources :templates, except: %i[ show destroy ], controller: "message_templates", as: :templates do
    member do
      patch :archive
      patch :restore
    end
  end

  # Follow-up task schedules: listed, written, edited, archived and restored by
  # any member. A schedule is never deleted.
  resources :schedules, except: %i[ show destroy ], controller: "task_schedules", as: :schedules do
    member do
      patch :archive
      patch :restore
    end
  end
  # Stopping a schedule running on a deal or contact.
  resources :schedule_runs, only: [] do
    member do
      patch :stop
    end
  end

  get "today" => "needs_attention#show", as: :today
  patch "today/dismiss_getting_started" => "needs_attention#dismiss_getting_started", as: :dismiss_getting_started
  get "attention" => "needs_attention#show", as: :needs_attention
  get "attention/deals" => "needs_attention#deals", as: :deals_without_next_task
  get "reports" => "reports#show", as: :reports
  get "search" => "search#show", as: :search
  get "pickers/:kind" => "pickers#show", as: :record_picker

  # One change (a tag, archive or restore, a deal's owner or stage) to every
  # row picked on a contacts, companies or deals list.
  post "bulk/:record_type" => "bulk_edits#create", as: :bulk_edit,
    constraints: { record_type: /contacts|companies|deals/ }

  # Review likely duplicate contacts or companies and dismiss false positives.
  get "duplicates/:record_type" => "duplicates#index", as: :duplicates,
    constraints: { record_type: /contacts|companies/ }
  post "duplicates/:record_type/dismiss" => "duplicates#dismiss", as: :dismiss_duplicate,
    constraints: { record_type: /contacts|companies/ }

  # The CSV import stepper: upload, map columns, dry run and confirm.
  resource :import, only: %i[ new create destroy ] do
    get :mapping
    patch :mapping, action: :update_mapping
    get :preview
    post :run
  end

  # Activities and tasks logged from a contact, company or deal page.
  concern :trackable do
    resources :activities, only: %i[ index create ]
    resources :tasks, only: :create
    # A message template filled in for this record, for the composer.
    resources :templates, only: :show, controller: "template_renders", as: :message_templates
  end

  # Editing, removing and pinning an entry once it is on a timeline.
  resources :activities, only: %i[ edit update destroy ] do
    member do
      patch :pin
      patch :unpin
    end
  end

  # Files kept on a contact, company or deal, always served as downloads.
  concern :attachable do
    resources :files, only: %i[ create show destroy ], controller: "record_files"
  end

  # Starting a follow-up schedule on a deal or contact.
  concern :schedulable do
    resources :schedule_runs, only: :create
  end

  # Merging a duplicate (the record in the path) into another of its kind:
  # a preview with ?into=, then a confirmed POST (RecordMerge does the work).
  concern :mergeable do |options|
    member do
      get :merge, to: "record_merges#new", defaults: { record_type: options[:record_type] }
      post :merge, to: "record_merges#create", defaults: { record_type: options[:record_type] }
    end
  end

  # Owner-only permanent erasure of a contact, company or deal:
  # an impact preview page, then a typed-confirmation POST (RecordErase does the work).
  concern :erasable do |options|
    member do
      get :erase, to: "record_erases#new", defaults: { record_type: options[:record_type] }
      post :erase, to: "record_erases#create", defaults: { record_type: options[:record_type] }
    end
  end

  # Links to records in connected apps (Link v1), on a deal's or company's rail.
  concern :linkable do
    resources :links, only: %i[ index create destroy ], controller: "linked_records" do
      patch :approve, on: :member
    end
  end

  resources :contacts, except: :destroy, concerns: %i[ trackable attachable schedulable ] do
    get :duplicates, on: :collection
    resource :avatar, only: %i[ show update destroy ], controller: "record_pictures"
    concerns :mergeable, record_type: "contacts"
    concerns :erasable, record_type: "contacts"
    member do
      patch :archive
      patch :restore
    end
  end

  resources :companies, except: :destroy, concerns: %i[ trackable attachable linkable ] do
    get :duplicates, on: :collection
    resource :logo, only: %i[ show update destroy ], controller: "record_pictures"
    concerns :mergeable, record_type: "companies"
    concerns :erasable, record_type: "companies"
    member do
      patch :archive
      patch :restore
    end
  end

  get "deals/board" => "deal_board#show", as: :deal_board
  patch "deals/board/:id" => "deal_board#update", as: :deal_board_move

  resources :deals, except: :destroy, concerns: %i[ trackable attachable schedulable linkable ] do
    resources :cairn_projects, only: %i[ new create ]
    concerns :erasable, record_type: "deals"
    member do
      patch :archive
      patch :restore
      patch :move, to: "deal_progress#move"
      patch :advance, to: "deal_progress#advance"
      patch :win, to: "deal_progress#win"
      patch :lose, to: "deal_progress#lose"
      patch :reopen, to: "deal_progress#reopen"
    end
  end

  resources :tasks, only: %i[ index new create edit update ] do
    member do
      patch :complete
      patch :reopen
      patch :reschedule
    end
  end

  # Public zero-PII agent discovery (disableable via RAPPORT_PUBLIC_DISCOVERY=false).
  get "llms.txt" => "discovery#llms_txt", as: :llms_txt, format: false
  get ".well-known/rapport.json" => "discovery#well_known", as: :well_known_rapport, format: false

  # Link v1: app-to-app pairing, previews and signed events (docs/guide/connected-apps.md).
  get ".well-known/lipford-dutch.json" => "link_api/discovery#show", as: :link_discovery, format: false
  scope "api/link/v1", module: "link_api", as: "link_api", format: false do
    post "pair" => "pairings#create", as: :pair
    get "connection" => "connections#show", as: :connection
    delete "connection" => "connections#destroy"
    post "previews" => "previews#create", as: :previews
    get "events" => "events#index", as: :events
    post "events" => "events#create"
    match "*path" => "base#not_found", via: :all
  end

  # Remote Streamable HTTP MCP endpoint (stateless, Bearer ApiToken auth).
  match "mcp" => "mcp#handle", via: %i[ get post delete ]

  # The Settings page: a list of the sections the member may open (SettingsHelper).
  get "settings" => "settings#show", as: :settings

  # Self-service API & agent tokens (Settings -> API & Agents).
  resources :api_tokens, path: "settings/api", only: %i[ index create ] do
    member do
      patch :revoke
    end
  end

  # Connected apps (owner-only Link v1 settings): pairing, pause, resume, disconnect.
  resources :connected_apps, path: "settings/connected_apps", only: %i[ index update destroy ] do
    collection do
      post :pairing_codes
      post :connect
    end
    member do
      patch :pause
      patch :resume
      patch :disconnect
      patch :forget
    end
  end

  # Outbound webhooks (owner-only settings UI).
  resources :webhooks, only: %i[ index show create update destroy ] do
    member do
      post :ping
      post "deliveries/:delivery_id/replay", action: :replay, as: :replay_delivery
    end
  end

  # Inbound lead capture webhooks (owner-only settings UI + public token receiver).
  resources :inbound_webhooks, only: %i[ index create update destroy ]
  post "hooks/in/:token" => "inbound_hooks#create", as: :inbound_hook

  # Core REST/JSON HTTP API v1 (Bearer ApiToken auth, RFC 9457 errors).
  namespace :api do
    namespace :v1 do
      get "me" => "meta#me"
      get "schema" => "meta#schema"
      get "openapi.json" => "meta#openapi", format: false
      get "skill.md" => "meta#skill", format: false

      concern :api_attachable do
        resources :files, only: %i[ index create show destroy ]
      end

      resources :contacts, only: %i[ index show create update ], concerns: :api_attachable do
        collection { post :upsert }
        member do
          post :archive
          post :restore
        end
      end

      resources :companies, only: %i[ index show create update ], concerns: :api_attachable do
        collection { post :upsert }
        member do
          post :archive
          post :restore
          get :timeline
        end
      end

      resources :deals, only: %i[ index show create update ], concerns: :api_attachable do
        collection { post :upsert }
        member do
          post :archive
          post :restore
          post :move
          post :advance
          post :win
          post :lose
          post :reopen
          get :stage_changes
        end
      end

      resources :tasks, only: %i[ index show create update ] do
        member do
          post :complete
          post :reopen
          post :reschedule
        end
      end

      resources :activities, only: %i[ index show create update destroy ] do
        member do
          post :pin
          post :unpin
        end
      end

      get "search" => "search#index"
      get "today" => "today#show"
      get "reports/summary" => "reports#summary"

      resources :saved_views, only: %i[ index show ]
      resources :templates, only: %i[ index show ] do
        member do
          post :render, action: :render_template
        end
      end
      resources :schedules, only: %i[ index show ] do
        member do
          post :start
        end
      end
      post "schedule_runs/:id/stop" => "schedule_runs#stop"
      post "bulk" => "bulk#create"
      get "events" => "events#index"
      match "*path" => "base#not_found", via: :all
    end
  end

  # Each member's private, read-only feed of open tasks for a calendar app;
  # the token in the link is the only credential.
  get "calendar/:token.ics" => "calendar_feeds#show", as: :calendar_feed, format: false, defaults: { format: "ics" }
  resource :calendar_token, only: :update

  root "needs_attention#show"
end
