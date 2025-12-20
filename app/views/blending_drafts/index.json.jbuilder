json.blending_drafts @blending_drafts do |draft|
  json.partial! "blending_drafts/blending_draft",
    blending_draft: draft,
    include_user: true,
    include_wine_profile: false,
    include_source_batches: false,
    include_trial_options: false,
    include_vessels: false,
    include_attachments: false
end



