class RenameVesselsIdToVesselIdInChats < ActiveRecord::Migration[8.0]
 def change
    rename_column :chats, :vessels_id, :vessel_id
  end
end
