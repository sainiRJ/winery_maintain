class AddVesselsIdToChats < ActiveRecord::Migration[8.0]
  def change
    add_reference :chats, :vessels, foreign_key: true

    reversible do |dir|
      dir.up do
        execute <<-SQL
          ALTER TABLE chats
          DROP CONSTRAINT IF EXISTS only_one_fk_present;
        SQL

        execute <<-SQL
          ALTER TABLE chats
          ADD CONSTRAINT only_one_fk_present
          CHECK (
            (wine_batch_id IS NOT NULL AND vineyard_block_id IS NULL AND vessels_id IS NULL) OR
            (wine_batch_id IS NULL AND vineyard_block_id IS NOT NULL AND vessels_id IS NULL) OR
            (wine_batch_id IS NULL AND vineyard_block_id IS NULL AND vessels_id IS NOT NULL)
          );
        SQL
      end

      dir.down do
        execute <<-SQL
          ALTER TABLE chats
          DROP CONSTRAINT only_one_fk_present;
        SQL

        execute <<-SQL
          ALTER TABLE chats
          ADD CONSTRAINT only_one_fk_present
          CHECK (
            (wine_batch_id IS NOT NULL AND vineyard_block_id IS NULL) OR
            (wine_batch_id IS NULL AND vineyard_block_id IS NOT NULL)
          );
        SQL
      end
    end
  end
end
