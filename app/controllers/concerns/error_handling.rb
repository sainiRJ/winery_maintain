module ErrorHandling
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordInvalid do |e|
      render_validation_errors e.record
    end

    rescue_from ActionController::ParameterMissing do |e|
      render_error e.message, status: :bad_request
    end

    rescue_from ArgumentError do |e|
      render_error e.message, status: :bad_request
    end
  end

  private

  def render_error(message, status: :unprocessable_entity)
    render json: { errors: [ message ] }, status: status
  end

  def render_errors(messages, status: :unprocessable_entity)
    render json: { errors: messages }, status: status
  end

  def render_validation_errors(record, status: :unprocessable_entity)
    render json: { errors: record.errors.full_messages }, status: status
  end
end
