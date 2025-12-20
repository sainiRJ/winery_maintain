# frozen_string_literal: true

# The BlendingDraftSourceBatch model tracks which wine batches are selected
# as source batches for a blending draft.
#
# This join model links source wine batches to a blending draft, allowing
# multiple source batches to be selected for the blend.
#
# Key Associations:
# - BlendingDraft: The draft this source batch belongs to
# - WineBatch: The source batch being used in the blend
class BlendingDraftSourceBatch < ApplicationRecord
  belongs_to :blending_draft
  belongs_to :wine_batch

  validates :wine_batch_id, uniqueness: { scope: :blending_draft_id }
end



