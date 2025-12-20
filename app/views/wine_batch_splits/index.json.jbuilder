json.paginated @wine_batch_splits,
  partial: "wine_batch_splits/wine_batch_split",
  as: :wine_batch_split,
  locals: {
    include_source_wine_batch: true,
    include_user: true,
    include_wine_batches: true
  }


