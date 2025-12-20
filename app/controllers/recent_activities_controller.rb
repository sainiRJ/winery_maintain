class RecentActivitiesController < ApplicationController
    before_action :set_team
    before_action :authorize_team_member

    def index
      activities = []

       # Fetch recent work orders for the team
       @team.work_orders.includes(:creator, :assignee, :completer)
        .order(updated_at: :desc).limit(5).each do |wo|
        activities << {
          type: "work_order",
          id: wo.id,
          description: "#{wo.title} (#{wo.status})",
          object_id: wo.id,
          object_type: "WorkOrder",
          timestamp: wo.updated_at
        }
      end

      # Fetch recent wine batches for the team
      @team.wine_batches.order(updated_at: :desc).limit(5).each do |wb|
        activities << {
          type: "batch_change",
          id: wb.id,
          description: "#{wb.name} - #{wb.state} (#{wb.current_volume_liters}L)",
          object_id: wb.id,
          object_type: "WineBatch",
          timestamp: wb.updated_at
        }
      end

       # Fetch recent measurements for the team
       @team.measurements.includes(:measurable, :user)
        .order(updated_at: :desc).limit(5).each do |m|
        measurable_name = case m.measurable_type
        when "WineBatch"
                           m.measurable&.name || "Unknown Wine Batch"
        when "VineyardBlock"
                           m.measurable&.name || "Unknown Vineyard Block"
        when "Vessel"
                           m.measurable&.name || "Unknown Vessel"
        else
                           "Unknown"
        end

        measurement_types = m.measurements&.keys&.join(", ") || "general"

        activities << {
          type: "test_result",
          id: m.id,
          description: "#{measurement_types} for #{measurable_name}",
          object_id: m.id,
          object_type: "Measurement",
          timestamp: m.updated_at
        }
      end

      # Fetch recent transfer events for the team
      @team.transfer_events.joins(:wine_batch)
        .includes(:wine_batch, :source_vessels, :destination_vessels)
        .order(updated_at: :desc).limit(5).each do |te|
        activities << {
          type: "transfer",
          id: te.id,
          description: "#{te.wine_batch&.name || 'Unknown batch'} (#{te.input_liters}L → #{te.output_liters}L)",
          object_id: te.id,
          object_type: "TransferEvent",
          timestamp: te.updated_at
        }
      end

      # Sort all activities by timestamp, descending, and take the top 7
      activities = activities.sort_by { |a| -a[:timestamp].to_i }.first(7)

      # Generate AI summary of recent activities
      summary = RecentActivitiesSummaryService.generate_cached_summary(activities)

      response_data = {
        summary: summary,
        activities: activities
      }

      Rails.logger.info "Recent Activities API Response: #{response_data.to_json}"

      render json: response_data
    end

    private

    def set_team
      @team = Team.find(params[:team_id])
    end

    def authorize_team_member
      head :forbidden unless current_user.member_of?(@team)
    end
end
