class WineBatchesController < ApplicationController
  before_action :set_team
  before_action :set_wine_batch,
    only: [ :show, :destroy, :update_juice_details, :trigger_assessment, :active_issues, :issue_history ]
  skip_before_action :authenticate_request!, only: [ :trigger_assessment ]
  before_action :allow_scheduled_access!, only: [ :trigger_assessment ]
  before_action :authorize_team_member
  before_action :authorize_team_admin,
    only: [ :destroy ]

  def index
    @wine_batches = @team.wine_batches
      .includes(
        # Assessments (for wine_batch.assessment)
        assessments: [],
        
        # Intake events with nested associations
        intake_event: {
          vineyard_blocks: :assessments
        },
        
        # Current vessels (needed for utilized_quantity_liters calculations)
        current_vessels: {
          intake_event_vessels: :intake_event
        },
        
        # Wine batch splits with all nested associations
        wine_batch_splits: {
          user: [],
          wine_batch_split_batches: {
            wine_batch: {
              assessments: [],
              current_vessels: {
                intake_event_vessels: :intake_event
              }
            },
            vessels: []
          }
        },
        
        # Wine batch split (created from split) - through wine_batch_split_batch
        wine_batch_split_batch: {
          wine_batch_split: {
            user: [],
            source_wine_batch: {
              assessments: []
            },
            wine_batch_split_batches: {
              wine_batch: {
                assessments: [],
                current_vessels: {
                  intake_event_vessels: :intake_event
                }
              },
              vessels: []
            }
          }
        },
        
        # Blending events
        originating_blending_event: {
          wine_batch: {
            assessments: []
          },
          blending_event_batches: {
            wine_batch: {
              assessments: []
            }
          }
        },
        blending_event_batch: {
          blending_event: {
            wine_batch: {
              assessments: []
            },
            blending_event_batches: {
              wine_batch: {
                assessments: []
              }
            }
          }
        },
        
        # Bottling events
        bottling_event: {
          bottling_lot: [],
          bottling_containers: []
        },
        bottling_events: {
          bottling_lot: [],
          bottling_containers: []
        },
        
        # Wine profile
        wine_profile: [],
        
        # Measurements (including those copied from source batch during split)
        measurements: {
          user: [],
          work_order: []
        }
      )
    
    @wine_batches = @wine_batches.where(wine_profile_id: params[:wine_profile_id]) if params[:wine_profile_id]
    @wine_batches = @wine_batches.where("name ILIKE ?", "%#{params[:name]}%") if params[:name].present?
    if params[:state].present?
      states = params[:state].is_a?(Array) ? params[:state] : params[:state].to_s.split(",")
      @wine_batches = @wine_batches.where(state: states)
    end
    @wine_batches = apply_sort(@wine_batches)
    @wine_batches = paginate(@wine_batches)

    render :index
  end

  def list
    @wine_batches = @team.wine_batches.select(:id, :name, :current_volume_liters, :state).includes(:intake_event).order(:name)
    
    render json: @wine_batches.map { |batch| { id: batch.id, name: batch.name, volume_liters: batch.current_volume_liters, state: batch.state, vintage_year: batch.intake_event&.vintage_year } }
  end

  def show
    render :show
  end

  def update
    @wine_batch = @team.wine_batches.find(params[:id])
    intake_event = @wine_batch.intake_event

    # Extract juice params for intake_event
    juice_params = {}
    juice_params[:total_juice_quantity] = wine_batch_params[:total_juice_quantity] if wine_batch_params.key?(:total_juice_quantity)
    juice_params[:free_run_juice_quantity] = wine_batch_params[:free_run_juice_quantity] if wine_batch_params.key?(:free_run_juice_quantity)

    # Extract wine batch params
    batch_params = {}
    batch_params[:wine_profile_id] = wine_batch_params[:wine_profile_id] if wine_batch_params.key?(:wine_profile_id)
    batch_params[:current_volume_liters] = wine_batch_params[:current_volume_liters] if wine_batch_params.key?(:current_volume_liters)

    success = true
    success &&= @wine_batch.update(batch_params) if batch_params.present?
    if intake_event && juice_params.present?
      success &&= intake_event.update(juice_params)
    end

    if success
      render :show
    else
      render_validation_errors(@wine_batch)
    end
  end

  def destroy
    @wine_batch.destroy
    head :no_content
  end

  def update_juice_details
    @wine_batch = @team.wine_batches.find(params[:id])
    intake_event = @wine_batch.intake_event

    unless intake_event
      render json: { error: "No intake event found for this wine batch" }, status: :unprocessable_entity
      return
    end

    current_total = intake_event.total_juice_quantity || 0
    new_total = juice_details_params[:total_juice_quantity]
    
    if juice_details_params.key?(:total_juice_quantity) && new_total != current_total
      @wine_batch.current_vessels.each do |vessel|
        vessel.update!(current_utilization_liters: 0)
        update_intake_event_vessel_utilization(vessel, 0)
      end
      
      if new_total > 0
        distribute_juice_across_vessels(new_total)
      end
    end

    ApplicationRecord.transaction do
      if intake_event.update(juice_details_params)
        @wine_batch.update!(current_volume_liters: new_total)
        render :show
      else
        render_validation_errors(intake_event)
      end
    end
  rescue => e
    render json: { errors: [e.message] }, status: :unprocessable_entity
  end

  # New action to get alerts
  def alerts
    # Get wine batches that have urgent or attention assessments
    # Use joins to get the latest assessment for each wine batch
    @alerts = @team.wine_batches
      .joins(:assessments)
      .where(assessments: { status: [ "urgent", "attention" ] })
      .where(
        "assessments.id = (
          SELECT id FROM assessments a2
          WHERE a2.assessable_type = 'WineBatch' AND a2.assessable_id = wine_batches.id
          ORDER BY a2.assessed_at DESC
          LIMIT 1
        )"
      )
      .order(Arel.sql("CASE WHEN assessments.status = 'urgent' THEN 0 ELSE 1 END"))
      .order("assessments.assessed_at DESC")

    # Use new LLM-powered summary method
    summary = WineBatchAlertSummaryService.generate_cached_alerts_summary(@alerts)

    render json: summary
  end

  # New action to get latest assessment for a specific wine batch
  def latest_assessment
    assessment = @wine_batch.assessment

    if assessment.present?
      render json: {
        status: assessment.status,
        content: assessment.content,
        assessed_at: convert_utc_to_team_timezone(assessment.assessed_at, @team),
        user_id: assessment.user_id,
        previous_assessment_id: assessment.previous_assessment_id
      }
    else
      render json: {
        status: nil,
        content: nil,
        assessed_at: nil,
        user_id: nil,
        previous_assessment_id: nil
      }
    end
  end

  # New action to get active issues for a specific wine batch
  def active_issues
    # Get active (open) issues for this specific wine batch
    active_issues = @wine_batch.assessment_issues
      .open
      .includes(:created_by_assessment)
      .order(severity: :desc, created_at: :desc)

    # COMMENTED OUT: No longer fetching latest_assessment since we don't parse existing_issues from content
    # latest_assessment = @wine_batch.assessments.recent.first

    # Format the response to match the expected structure
    formatted_issues = active_issues.map do |issue|
      {
        id: issue.id,
        description: issue.description,
        severity: issue.severity,
        status: issue.issue_status,
        created_at: convert_utc_to_team_timezone(issue.created_at, @team),
        created_by_assessment: issue.created_by_assessment&.id,
        created_by_assessment_date: convert_utc_to_team_timezone(issue.created_by_assessment&.assessed_at, @team)
      }
    end

    # COMMENTED OUT: existing_issues parsing from assessment content
    # This code attempted to parse existing_issues from assessment.content as JSON,
    # but content only stores plain text (not JSON). existing_issues are temporary
    # processing instructions that are executed immediately and not stored.
    # All real issues are already in the database and returned via formatted_issues above.
    existing_issues = []
    # if latest_assessment
    #   # Parse the assessment content to extract existing issues
    #   begin
    #     assessment_data = JSON.parse(latest_assessment.content)
    #     if assessment_data["existing_issues"]
    #       existing_issues = assessment_data["existing_issues"].map do |existing_issue|
    #         {
    #           id: existing_issue["issue_id"],
    #           description: "Existing issue being monitored/updated",
    #           severity: "attention", # Default to attention for existing issues
    #           status: "open",
    #           action: existing_issue["action"],
    #           monitoring_notes: existing_issue["monitoring_notes"],
    #           update_details: existing_issue["update_details"],
    #           resolution_evidence: existing_issue["resolution_evidence"],
    #           created_at: convert_utc_to_team_timezone(latest_assessment.assessed_at, @team),
    #           created_by_assessment: latest_assessment.id,
    #           created_by_assessment_date: convert_utc_to_team_timezone(latest_assessment.assessed_at, @team)
    #         }
    #       end
    #     end
    #   rescue JSON::ParserError
    #     # If assessment content is not JSON, skip existing issues
    #     Rails.logger.warn("Could not parse assessment content as JSON for wine batch #{@wine_batch.id}")
    #   end
    # end

    # Combine active issues and existing issues, ordered by severity
    all_issues = formatted_issues + existing_issues
    all_issues.sort_by! { |issue| [ issue[:severity] == "urgent" ? 0 : 1, issue[:created_at] ] }

    render json: {
      batch_id: @wine_batch.id,
      batch_name: @wine_batch.name,
      active_issues: all_issues,
      total_count: all_issues.count,
      urgent_count: all_issues.count { |issue| issue[:severity] == "urgent" },
      attention_count: all_issues.count { |issue| issue[:severity] == "attention" }
    }
  end

  def issue_history
    # Get complete issue history for this wine batch
    issue_history_data = @wine_batch.issue_history
    
    render json: {
      batch_id: @wine_batch.id,
      batch_name: @wine_batch.name,
      **issue_history_data
    }
  end

  def trigger_assessment
    # set_team and set_wine_batch already run
    trigger_timestamp = Time.current
    triggering_model = self.class.name # WineBatchesController
    triggering_model_id = @wine_batch.id
    triggering_user_id = current_user&.id

    Rails.logger.info("=" * 80)
    Rails.logger.info("[ASSESSMENT TRIGGER] Manual Wine Batch Assessment Triggered")
    Rails.logger.info("  Triggering Model: #{triggering_model} (ID: #{triggering_model_id})")
    Rails.logger.info("  Triggering User ID: #{triggering_user_id || 'nil'}")
    Rails.logger.info("  Timestamp: #{trigger_timestamp.iso8601(6)}")
    Rails.logger.info("=" * 80)

    # Use the shared enqueue method with locking
    # This ensures consistent behavior with automatic triggers
    if @wine_batch.send(:enqueue_wine_batch_assessment_with_lock,
      wine_batch: @wine_batch,
      triggering_model: triggering_model,
      triggering_model_id: triggering_model_id,
      triggering_user_id: triggering_user_id,
      trigger_timestamp: trigger_timestamp
    )
      render json: { message: "Assessment triggered for wine batch." }, status: :accepted
    else
      render json: { message: "Assessment already being processed for this wine batch." }, status: :conflict
    end
  rescue => e
    Rails.logger.error("[ASSESSMENT TRIGGER] Error in manual trigger_assessment for wine batch #{@wine_batch.id}: #{e.message}")
    render json: { errors: [e.message] }, status: :internal_server_error
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def set_wine_batch
    @wine_batch = @team.wine_batches
      .includes(
        assessments: [],
        intake_event: { vineyard_blocks: :assessments },
        current_vessels: { intake_event_vessels: :intake_event },
        wine_batch_splits: {
          user: [],
          wine_batch_split_batches: {
            wine_batch: {
              assessments: [],
              current_vessels: { intake_event_vessels: :intake_event }
            },
            vessels: []
          }
        },
        wine_batch_split_batch: {
          wine_batch_split: {
            user: [],
            source_wine_batch: { assessments: [] },
            wine_batch_split_batches: {
              wine_batch: {
                assessments: [],
                current_vessels: { intake_event_vessels: :intake_event }
              },
              vessels: []
            }
          }
        },
        originating_blending_event: {
          wine_batch: { assessments: [] },
          blending_event_batches: { wine_batch: { assessments: [] } }
        },
        blending_event_batch: {
          blending_event: {
            wine_batch: { assessments: [] },
            blending_event_batches: { wine_batch: { assessments: [] } }
          }
        },
        bottling_event: { bottling_lot: [], bottling_containers: [] },
        bottling_events: { bottling_lot: [], bottling_containers: [] },
        wine_profile: [],
        measurements: { user: [], work_order: [] }
      )
      .find(params[:id])
  end

  def authorize_team_member
    # Allow API key authenticated requests to bypass team member check
    return if @api_key_authenticated
    head :forbidden unless current_user.member_of?(@team)
  end

  def authorize_team_admin
    head :forbidden unless current_user.admin_of?(@team)
  end

  def wine_batch_params
    return {} if params[:wine_batch].blank?

    params.require(:wine_batch).permit(
      :wine_profile_id,
      :total_juice_quantity,
      :free_run_juice_quantity,
      :current_volume_liters
    ).tap do |whitelisted|
      whitelisted[:total_juice_quantity] = whitelisted[:total_juice_quantity].to_f if whitelisted[:total_juice_quantity].present?
      whitelisted[:free_run_juice_quantity] = whitelisted[:free_run_juice_quantity].to_f if whitelisted[:free_run_juice_quantity].present?
      whitelisted[:current_volume_liters] = whitelisted[:current_volume_liters].to_f if whitelisted[:current_volume_liters].present?
    end
  end

  def juice_details_params
    # Handle both nested and root-level parameters
    permitted_params = if params[:wine_batch].present?
      params.require(:wine_batch)
    else
      params
    end

    permitted_params.permit(
      :quantity_kg,
      :quantity_liters,
      :total_juice_quantity,
      :free_run_juice_quantity,
      :berry_weight,
      :cluster_weight,
      :fruit_condition
    ).tap do |whitelisted|
      # Convert numeric fields to float
      [ :quantity_kg, :quantity_liters, :total_juice_quantity,
       :free_run_juice_quantity, :berry_weight, :cluster_weight ].each do |field|
        whitelisted[field] = whitelisted[field].to_f if whitelisted[field].present?
      end
    end
  end

  def allow_scheduled_access!
    # Check for API key first
    api_key = request.headers["X-Api-Key"]
    expected_key = ENV["SCHEDULE_API_KEY"]

    if expected_key.present? && ActiveSupport::SecurityUtils.secure_compare(api_key.to_s, expected_key)
      # For API key auth, we need to skip the authorize_team_member check
      # by setting a flag that authorize_team_member can check
      @api_key_authenticated = true
      return # API key is valid
    end

    # If no valid API key, try JWT authentication
    begin
      authenticate_request!
    rescue
      render json: { errors: [ "Unauthorized" ] }, status: :unauthorized
    end
  end

  def update_intake_event_vessel_utilization(vessel, new_utilization)
    vessel.intake_event_vessels.each do |intake_event_vessel|
      intake_event_vessel.update!(utilized_quantity_liters: new_utilization)
    end
  end

  def distribute_juice_across_vessels(total_juice_quantity)
    vessels = @wine_batch.current_vessels.order(:id)
    return if vessels.empty?
    
    remaining_juice = total_juice_quantity
    
    vessels.each do |vessel|
      break if remaining_juice <= 0
      
      # Calculate how much juice this vessel can hold
      vessel_capacity = vessel.capacity_liters
      juice_for_this_vessel = [remaining_juice, vessel_capacity].min
      
      # Update vessel utilization
      vessel.update!(current_utilization_liters: juice_for_this_vessel)
      update_intake_event_vessel_utilization(vessel, juice_for_this_vessel)
      
      remaining_juice -= juice_for_this_vessel
    end
    
    # If there's still remaining juice after filling all vessels, raise an error
    if remaining_juice > 0
      total_capacity = vessels.sum(&:capacity_liters)
      raise ArgumentError, "Total juice quantity (#{total_juice_quantity}L) exceeds total vessel capacity (#{total_capacity}L). Remaining: #{remaining_juice}L"
    end
  end
end
