class AdditivesController < ApplicationController
  before_action :set_additive

  def update
    if marking_complete_before_work_order_in_progress?
      render json: { error: "Cannot mark additive complete before work order is in progress" }, status: :forbidden
    elsif @additive.update(additive_params)
      render json: @additive, status: :ok
    else
      render json: { errors: @additive.errors.full_messages }, status: :unprocessable_entity
    end
  end

  private
  def set_additive
    @additive = Additive.find(params[:id])
  end

  def additive_params
    params.require(:additive).permit(:status)
  end

  def marking_complete_before_work_order_in_progress?
    additive_params[:status] == "complete" && @additive.work_order.status != "in_progress"
  end
end
