Rails.application.routes.draw do
  scope "/", defaults: { format: :json } do
    resource :user,
      only: [ :show, :update ]

    # Add new route for creating user with team membership
    post "/users/with_team_membership", to: "users#create_with_team_membership"

    resource :assistant,
      only: [ :create ]

    # Team profile routes
    resources :team_profiles, only: [ :show, :create, :update, :destroy ] do
      collection do
        get :current
        get :completion_status
      end
      member do
        patch :update_section
      end
    end

    resources :teams do
      resource :config, only: [ :show, :update ], controller: :team_configs
      resources :memberships, only: [ :create, :update, :destroy ], controller: :team_memberships
      resources :assessments, only: [ :index, :create, :update ]
      resources :assessment_issues, only: [ :create, :update ]

      # Nested index routes for vineyard_blocks
      resources :vineyard_blocks do
        collection do
          get :alerts
        end
        resources :intake_events, only: [ :index ]
        resources :measurements, only: [ :index ]
        resources :work_orders, only: [ :index ]
        resources :chats, only: [ :create ], controller: :vineyard_blocks_assistant
        post :trigger_assessment, on: :member
        get :active_issues, on: :member
        get :issue_history, on: :member
      end

      resources :wine_profiles do
        resources :wine_batches, only: [ :index ]
        resources :bottling_lots, only: [ :index ]
      end

      # Nested index routes for vessels
      resources :vessels do
        resources :work_orders, only: [ :index ]
        resources :measurements, only: [ :index ]
        resources :chats, only: [ :create ], controller: :vessels_assistant
      end

      # Vessel chat messages route
      resources :chats, only: [ :index, :show, :destroy ] do
        resources :vessel_messages, only: [ :create ], controller: :vessels_assistant
      end

      resources :intake_events do
        collection do
          post :calculate_juice_quantity
        end
      end

      resources :wine_batches, only: [ :index, :show, :update, :destroy ] do
        collection do
          get :alerts
          get :list
        end
        member do
          get :active_issues
          get :issue_history
        end
        resource :intake_event, only: :show, singular: true
        resources :transfer_events, only: [ :index ]
        resources :work_orders, only: [ :index ]
        resources :measurements, only: [ :index ]
        resources :chats, only: [ :create ], controller: :wine_batch_assistant
        patch :update_juice_details, on: :member
        post :trigger_assessment, on: :member
      end

      resources :transfer_events
      resources :blending_events, except: [ :update ]
      resources :blending_drafts, except: [ :destroy ] do
        member do
          post :submit
          post :calculate_source_vessel_amounts
          post :calculate_destination_vessel_amounts
        end
        collection do
          get :find_by_source_batches
          post :save_as_draft
          post :blending_planning_chat, to: "blending_planning_assistant#create"
        end
      end
      resources :wine_batch_splits, except: [ :update ] do
        get "draft/:wine_batch_id", to: "wine_batch_splits#draft", on: :collection, as: :draft  # GET /teams/:team_id/wine_batch_splits/draft/:wine_batch_id
        post :save_as_draft, on: :collection
        post :save_as_draft, on: :member  # Same endpoint works for both create and update
      end

      resources :bottling_events do
        collection do
          post :bottling_planning_chat, to: "bottling_planning_assistant#create"
        end
      end
      resources :bottling_lots, except: [ :create ]

      resources :work_orders do
        get :sensory_evaluations, on: :member
        get :sensory_evaluations, on: :collection
        patch :update_completion_notes, on: :member
        post :save_as_draft, on: :member
        post :calculation, on: :member
        
        collection do
          post :additive_planning_chat, to: "additive_planning_assistant#create"
        end
      end

      # File upload endpoint
      resources :file_uploads, only: [ :create, :destroy ]
      
      # Vessel AI Processing endpoints
      resources :vessel_ai_processing, only: [] do
        collection do
          post :process_input
          post :upload_files
          post :process_voice
          post :process_photo
          post :process_qr_scan
          post :process_text
        end
      end
      
      resources :measurements do
        get :supported, on: :collection
      end

      resources :sensory_evaluations do
        member do
          delete "attachments/:attachment_id", to: "sensory_evaluations#destroy_attachment", as: :destroy_attachment
        end
      end

      resources :users, controller: :team_users do
        resources :intake_events, only: [ :index ]
        resources :transfer_events, only: [ :index ]
        resources :blending_events, only: [ :index ]
        resources :bottling_events, only: [ :index ]
        resources :measurements, only: [ :index ]
      end

      # Grouped chats with different controllers
      resources :chats, only: [ :index, :show, :create, :destroy ] do
        resources :messages, only: [ :create ], controller: :wine_batch_assistant
        post :save_messages, on: :member, to: "chats#save_messages"
      end

      resources :chats, only: [ :index, :show, :create, :destroy ] do
        resources :messages_vine, only: [ :create ], controller: :vineyard_blocks_assistant
      end

      resources :chats, only: [ :index, :show, :create, :destroy ] do
        resources :vessels, only: [ :create ], controller: :vessels_assistant
      end
      post "wine_intake_chat/messages", to: "wine_intake_assistant#create"
      get "recent_activities", to: "recent_activities#index"
      resources :wine_batches do
        resources :wine_batch_alerts, only: [ :index ]
      end
    end
      resources :teams do
          resources :wine_batches do
            resources :transfer_events, only: [ :index, :create ]
          end
      end

    post "/auth/:provider", to: "auth#create", as: :provider_auth

    # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
    # Can be used by load balancers and uptime monitors to verify that the app is live.
    get "up" => "rails/health#show", as: :rails_health_check

    # Defines the root path route ("/")
    root to: proc { [ 200, {}, [ "cuvaide api" ] ] }

    resources :stripe, only: [ :index, :create ] do
      collection do
        post :cancel_subscription
        post :update_subscription
        post :webhook
      end
    end
    resources :additives, only: [ :update ]
    end
  end
