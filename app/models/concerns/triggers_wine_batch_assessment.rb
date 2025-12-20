# frozen_string_literal: true

# The TriggersWineBatchAssessment concern provides an automatic mechanism for
# triggering wine batch assessments when significant events occur. Models that
# include this concern will automatically schedule assessment jobs for affected
# wine batches after database commits.
#
# This concern follows the observer pattern to ensure wine batches are regularly
# evaluated without requiring explicit calls throughout the application.
#
# @example Adding to a model that affects wine batches
#   class Measurement < ApplicationRecord
#     include TriggersWineBatchAssessment
#
#     belongs_to :wine_batch
#
#     private
#
#     def wine_batches_to_assess
#       [wine_batch]
#     end
#   end
#
# @example Conditional triggering
#   class WineBatch < ApplicationRecord
#     include TriggersWineBatchAssessment
#
#     # ... other code ...
#
#     private
#
#     def wine_batches_to_assess
#       [self]
#     end
#
#     def should_trigger_assessment?
#       # Only trigger on state changes
#       saved_change_to_state?
#     end
#   end
module TriggersWineBatchAssessment
  extend ActiveSupport::Concern

  included do
    after_commit :trigger_wine_batch_assessment,
      if: :should_trigger_assessment?
  end

  private

  # Triggers assessment jobs for all wine batches returned by wine_batches_to_assess.
  # This method is called automatically after a successful database commit
  # if should_trigger_assessment? returns true.
  #
  # @return [void]
  def trigger_wine_batch_assessment
    # Enhanced logging: Track which model triggered the assessment
    trigger_timestamp = Time.current
    triggering_model = self.class.name
    triggering_model_id = id
    triggering_user_id = get_triggering_user_id
    
    Rails.logger.info("=" * 80)
    Rails.logger.info("[ASSESSMENT TRIGGER] Wine Batch Assessment Triggered")
    Rails.logger.info("  Triggering Model: #{triggering_model} (ID: #{triggering_model_id})")
    Rails.logger.info("  Triggering User ID: #{triggering_user_id || 'nil'}")
    Rails.logger.info("  Timestamp: #{trigger_timestamp.iso8601(6)}")
    Rails.logger.info("  Transaction ID: #{ActiveRecord::Base.connection.current_transaction.try(:object_id) || 'N/A'}")
    Rails.logger.info("=" * 80)
    
    wine_batches_to_assess.each do |wine_batch|
      enqueue_wine_batch_assessment_with_lock(
        wine_batch: wine_batch,
        triggering_model: triggering_model,
        triggering_model_id: triggering_model_id,
        triggering_user_id: triggering_user_id,
        trigger_timestamp: trigger_timestamp
      )
    end
  end
  
  # Checks if a job with the same class and entity_id is already enqueued (not finished)
  # within a recent time window to prevent duplicate triggers
  #
  # Uses a two-tier approach:
  # 1. Primary: Check SolidQueue jobs table (works in production with :solid_queue adapter)
  # 2. Fallback: Check for recent assessments (works with :async adapter in development)
  def job_already_enqueued?(job_class, entity_id, user_id = nil)
    # Primary check: SolidQueue jobs table (if available and table exists)
    if defined?(SolidQueue::Job) && ActiveRecord::Base.connection.table_exists?('solid_queue_jobs')
      begin
        # Look for jobs that:
        # 1. Match the job class name
        # 2. Have the same first argument (entity_id) - using JSON extraction for PostgreSQL
        # 3. Are not finished (finished_at is nil)
        # 4. Were created in the last 30 seconds (to prevent duplicates from rapid triggers)
        
        # Arguments column stores the full serialized hash: {"job_class": "...", "arguments": [entity_id, {...}], ...}
        # We need to extract: arguments->'arguments'->>0 to get the first argument (entity_id)
        exists = SolidQueue::Job
          .where(class_name: job_class.name)
          .where("arguments::json->'arguments'->>0 = ?", entity_id.to_s)
          .where(finished_at: nil)
          .where("created_at > ?", 30.seconds.ago)
          .exists?
        
        result = exists ? 'FOUND' : 'NOT FOUND'
        Rails.logger.info("[ASSESSMENT TRIGGER] Duplicate check (SolidQueue) for #{job_class.name} entity_id=#{entity_id}: #{result}")
        
        if exists
          # Log details about the existing job
          existing_job = SolidQueue::Job
            .where(class_name: job_class.name)
            .where("arguments::json->'arguments'->>0 = ?", entity_id.to_s)
            .where(finished_at: nil)
            .where("created_at > ?", 30.seconds.ago)
            .order(created_at: :desc)
            .first
          if existing_job
            Rails.logger.info("[ASSESSMENT TRIGGER] Existing job details: ID=#{existing_job.id}, Created=#{existing_job.created_at.iso8601(6)}")
          end
          return true
        end
      rescue => e
        Rails.logger.warn("[ASSESSMENT TRIGGER] SolidQueue check failed: #{e.message}, falling back to assessment check")
        # Fall through to fallback check
      end
    end
    
    # Fallback check: Recent assessments (works with :async adapter)
    # This catches duplicates because if a job was recently enqueued and executed,
    # an assessment was likely created recently. We use a 60-second window to cover
    # job execution time (~9 seconds) plus buffer for timing variations.
    assessable_type = determine_assessable_type_from_job_class(job_class)
    
    if assessable_type
      begin
        recent_assessment = Assessment
          .where(assessable_type: assessable_type, assessable_id: entity_id)
          .where('created_at > ?', 60.seconds.ago)
          .exists?
        
        if recent_assessment
          Rails.logger.info("[ASSESSMENT TRIGGER] Fallback duplicate check: Found recent assessment for #{assessable_type} #{entity_id} (within last 60 seconds)")
          return true
        else
          Rails.logger.info("[ASSESSMENT TRIGGER] Fallback duplicate check: No recent assessment for #{assessable_type} #{entity_id}")
        end
      rescue => e
        Rails.logger.warn("[ASSESSMENT TRIGGER] Fallback assessment check failed: #{e.message}")
        # Allow job to be enqueued if fallback check fails
      end
    end
    
    false
  end
  
  # Determines the assessable_type from a job class name
  # Used for fallback duplicate checking when SolidQueue is not available
  def determine_assessable_type_from_job_class(job_class)
    case job_class.name
    when 'AssessWineBatchJob'
      'WineBatch'
    when 'AssessVineyardBlockJob'
      'VineyardBlock'
    else
      nil
    end
  end

  # Enqueues an assessment job for a wine batch with proper locking and duplicate checking.
  # This method is used by both the automatic trigger, manual queue_initial_assessment, and API endpoints.
  #
  # @param wine_batch [WineBatch] The wine batch to assess
  # @param triggering_model [String] The model class name that triggered the assessment
  # @param triggering_model_id [Integer] The ID of the triggering model
  # @param triggering_user_id [Integer, nil] The user ID who triggered the assessment
  # @param trigger_timestamp [Time] The timestamp when the trigger occurred
  # @return [Boolean] True if job was enqueued, false if skipped (duplicate or lock failed)
  def enqueue_wine_batch_assessment_with_lock(
    wine_batch:,
    triggering_model: self.class.name,
    triggering_model_id: id,
    triggering_user_id: get_triggering_user_id,
    trigger_timestamp: Time.current
  )
    # Use PostgreSQL advisory lock to prevent concurrent assessment triggers
    # This prevents race conditions when multiple models trigger simultaneously
    # Use a simple hash based on entity ID (PostgreSQL advisory locks use bigint)
    # We use a namespace constant (1000000) + entity_id to ensure uniqueness
    lock_key = 1_000_000 + wine_batch.id
    
    Rails.logger.info("[ASSESSMENT TRIGGER] Attempting to acquire lock for wine batch #{wine_batch.id} (lock_key: #{lock_key})")
    
    # Use session-level advisory lock (not transaction-level, since after_commit runs after transaction)
    # pg_try_advisory_lock returns true if lock acquired, false if already locked (non-blocking)
    # Must be explicitly released with pg_advisory_unlock
    lock_acquired = ActiveRecord::Base.connection.execute(
      "SELECT pg_try_advisory_lock(#{lock_key})"
    ).first["pg_try_advisory_lock"]
    
    unless lock_acquired
      Rails.logger.warn("[ASSESSMENT TRIGGER] Failed to acquire lock for wine batch #{wine_batch.id} - another trigger is processing")
      return false
    end
    
    Rails.logger.info("[ASSESSMENT TRIGGER] Lock acquired for wine batch #{wine_batch.id}")
    
    begin
      # Check for duplicates again (now we have exclusive access)
      duplicate_check_result = job_already_enqueued?(AssessWineBatchJob, wine_batch.id, triggering_user_id)
      
      if duplicate_check_result
        Rails.logger.info("[ASSESSMENT TRIGGER] Skipping duplicate AssessWineBatchJob for wine batch #{wine_batch.id}")
        Rails.logger.info("  Triggered by: #{triggering_model} (ID: #{triggering_model_id})")
        Rails.logger.info("  Duplicate job already enqueued")
        return false
      end
      
      Rails.logger.info("[ASSESSMENT TRIGGER] Enqueuing AssessWineBatchJob for wine batch #{wine_batch.id}")
      Rails.logger.info("  Triggered by: #{triggering_model} (ID: #{triggering_model_id})")
      Rails.logger.info("  User ID: #{triggering_user_id || 'nil'}")
      Rails.logger.info("  Timestamp: #{trigger_timestamp.iso8601(6)}")
      
      AssessWineBatchJob.perform_later(wine_batch.id, user_id: triggering_user_id)
      
      Rails.logger.info("[ASSESSMENT TRIGGER] Job enqueued successfully for wine batch #{wine_batch.id}")
      return true
    ensure
      # Always release the lock, even if an error occurs
      begin
        unlock_result = ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_unlock(#{lock_key})"
        ).first["pg_advisory_unlock"]
        
        if unlock_result
          Rails.logger.info("[ASSESSMENT TRIGGER] Lock released for wine batch #{wine_batch.id}")
        else
          Rails.logger.warn("[ASSESSMENT TRIGGER] Failed to release lock for wine batch #{wine_batch.id} (lock may not have been held)")
        end
      rescue => e
        Rails.logger.error("[ASSESSMENT TRIGGER] Error releasing lock for wine batch #{wine_batch.id}: #{e.message}")
        # Lock will be released when connection closes, but log the error
      end
    end
  end

  # Returns an array of WineBatch objects that should be assessed based on
  # the current model instance's state. Including classes must override this method.
  #
  # @return [Array<WineBatch>] Wine batches that should be assessed
  # @note Override this method in the including class to specify which wine batches to assess
  def wine_batches_to_assess
    []
  end

  # Determines whether an assessment should be triggered for the current operation.
  # Defaults to true. Override in including class to implement conditional triggering.
  #
  # @return [Boolean] True if assessment should be triggered, false otherwise
  # @note Can be overridden to provide conditional triggering logic
  def should_trigger_assessment?
    true
  end

  # Returns the user ID of the user who caused the triggering event.
  # This method looks for user_id in the current model instance.
  # Including classes can override this method to provide custom user tracking logic.
  #
  # @return [Integer, nil] The user ID if available, nil otherwise
  def get_triggering_user_id
    # Look for user_id attribute in the current model
    respond_to?(:user_id) ? user_id : nil
  end
end
