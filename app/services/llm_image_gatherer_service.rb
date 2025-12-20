class LlmImageGathererService
  # Service to gather all relevant images for LLM context
  # This provides a scalable solution for sending images to the LLM

  def initialize(workable, chat)
    @workable = workable
    @chat = chat
    @team = workable.team
  end

  # Gather all relevant images for LLM context
  # Returns an array of chat message objects with images
  def gather_images
    images = []
    work_order_images = gather_sensory_evaluation_images
    sensory_eval_images = gather_sensory_evaluation_attachments

    Rails.logger.info "LlmImageGathererService: Found #{work_order_images.count} work order images and #{sensory_eval_images.count} sensory evaluation images"

    images.concat(work_order_images)
    images.concat(sensory_eval_images)

    Rails.logger.info "LlmImageGathererService: Total images gathered: #{images.count}"
     images.concat(gather_completion_notes_images)
    images
  end

  private

   def gather_completion_notes_images
    images = []

    # Get recent completed work orders with completion notes
    recent_work_orders = @team.work_orders
      .where(workable: @workable)
      .where.not(completion_notes: [ nil, "" ])
      .where(status: "completed")
      .order(completion_date: :desc)
      .limit(10)

    recent_work_orders.each do |work_order|
      work_order.work_order_attachments.where(file_type: "photo").limit(5).each do |attachment|
        if attachment.file.attached?
          img_io = StringIO.new(attachment.file.download)
          img_io.define_singleton_method(:content_type) { attachment.file.content_type }

          message = "Completion notes image from '#{work_order.title}': #{attachment.caption}"
          if work_order.completion_notes.present?
            notes_preview = work_order.completion_notes.truncate(100)
            message += " (Notes: #{notes_preview})"
          end

          images << @chat.build_user_msg(message, image: img_io)
        end
      end
    end

    images
  end

  def gather_sensory_evaluation_images
    images = []

    recent_evals = @team.work_orders
      .where(workable: @workable, type: "WorkOrders::SensoryEvaluationWorkOrder")
      .order(created_at: :desc)
      .limit(10)

    recent_evals.each do |eval|
      eval.work_order_attachments.where(file_type: "photo").limit(2).each do |attachment|
        if attachment.file.attached?
          img_io = StringIO.new(attachment.file.download)
          img_io.define_singleton_method(:content_type) { attachment.file.content_type }
          images << @chat.build_user_msg(
            "Sensory evaluation work order image: #{attachment.caption}",
            image: img_io
          )
        end
      end
    end

    images
  end

  def gather_sensory_evaluation_attachments
    images = []

    # Get actual sensory evaluation records (not work orders)
    recent_sensory_evals = @team.sensory_evaluations
      .where(evaluable: @workable)
      .includes(:sensory_evaluation_attachments)
      .order(evaluated_at: :desc)
      .limit(10)

    Rails.logger.info "LlmImageGathererService: Found #{recent_sensory_evals.count} sensory evaluations for #{@workable.class.name} #{@workable.id}"

    recent_sensory_evals.each do |evaluation|
      Rails.logger.info "LlmImageGathererService: Processing evaluation #{evaluation.id} with #{evaluation.sensory_evaluation_attachments.count} attachments"

      evaluation.sensory_evaluation_attachments.where(file_type: "photo").limit(2).each do |attachment|
        Rails.logger.info "LlmImageGathererService: Processing attachment #{attachment.id}, file attached: #{attachment.file.attached?}"

        if attachment.file.attached?
          img_io = StringIO.new(attachment.file.download)
          img_io.define_singleton_method(:content_type) { attachment.file.content_type }

          # Include evaluation context with the image
          evaluation_context = []
          evaluation_context << "Date: #{evaluation.evaluated_at.strftime('%Y-%m-%d')}"
          evaluation_context << "Evaluator: #{evaluation.user&.name || 'Unknown'}"

          if evaluation.evaluations.present?
            evaluation.evaluations.each do |type, value|
              if value.present? && value != "N/A"
                evaluation_context << "#{type.capitalize}: #{value}"
              end
            end
          end

          if evaluation.notes.present?
            evaluation_context << "Notes: #{evaluation.notes}"
          end

          context_text = evaluation_context.join(" | ")
          Rails.logger.info "LlmImageGathererService: Adding image with context: #{context_text}"
          images << @chat.build_user_msg(
            "Sensory evaluation image (#{context_text}): #{attachment.caption}",
            image: img_io
          )
        else
          Rails.logger.warn "LlmImageGathererService: Attachment #{attachment.id} has no file attached"
        end
      end
    end

    Rails.logger.info "LlmImageGathererService: Returning #{images.count} sensory evaluation images"
    images
  end
end
