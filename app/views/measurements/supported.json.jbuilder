json.array! @measurement_types do |type|
  json.id type.id
  json.type type.type
  json.unit type.unit
  json.description type.description
  json.min_value type.min_value
  json.max_value type.max_value
  json.wine type.wine
  json.vineyard type.vineyard
end
