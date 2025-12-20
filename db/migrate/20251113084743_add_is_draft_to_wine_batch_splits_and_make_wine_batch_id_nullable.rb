class AddIsDraftToWineBatchSplitsAndMakeWineBatchIdNullable < ActiveRecord::Migration[8.0]
  def change
    # Add is_draft to wine_batch_splits
    add_column :wine_batch_splits, :is_draft, :boolean, default: false, null: false
    
    # Add index for faster draft queries
    add_index :wine_batch_splits, [:source_wine_batch_id, :is_draft], 
      where: "is_draft = true",
      unique: true,
      name: "idx_wine_batch_splits_draft_unique"
    
    # Make split_at nullable for drafts (allow nil for incomplete drafts)
    change_column_null :wine_batch_splits, :split_at, true
    
    # Make wine_batch_id nullable in wine_batch_split_batches
    change_column_null :wine_batch_split_batches, :wine_batch_id, true
    
    # Remove the old unique index that doesn't allow nulls
    remove_index :wine_batch_split_batches, 
      name: "idx_wine_batch_split_batches_unique"
    
    # Add new unique index that only enforces uniqueness when wine_batch_id is not null
    # This allows multiple nulls (for drafts) but prevents duplicate wine_batch_ids per split
    add_index :wine_batch_split_batches, 
      [:wine_batch_split_id, :wine_batch_id], 
      unique: true,
      where: "wine_batch_id IS NOT NULL",
      name: "idx_wine_batch_split_batches_unique"
  end
end
