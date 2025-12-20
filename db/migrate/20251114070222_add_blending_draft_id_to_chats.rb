class AddBlendingDraftIdToChats < ActiveRecord::Migration[8.0]
  def change
    add_reference :chats, :blending_draft, null: true, foreign_key: true, index: true

    # Update the check constraint to allow blending_draft_id
    # Remove old constraint if it exists
    begin
      remove_check_constraint :chats, name: "only_one_fk_present"
    rescue ActiveRecord::StatementInvalid
      # Constraint doesn't exist, which is fine
    end
    
    # Add new constraint that allows blending_draft_id
    add_check_constraint :chats,
      "wine_batch_id IS NOT NULL AND vineyard_block_id IS NULL AND vessel_id IS NULL AND blending_draft_id IS NULL OR " \
      "wine_batch_id IS NULL AND vineyard_block_id IS NOT NULL AND vessel_id IS NULL AND blending_draft_id IS NULL OR " \
      "wine_batch_id IS NULL AND vineyard_block_id IS NULL AND vessel_id IS NOT NULL AND blending_draft_id IS NULL OR " \
      "wine_batch_id IS NULL AND vineyard_block_id IS NULL AND vessel_id IS NULL AND blending_draft_id IS NOT NULL",
      name: "only_one_fk_present"
  end
end

