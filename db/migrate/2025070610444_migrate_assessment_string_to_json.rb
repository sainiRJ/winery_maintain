class MigrateAssessmentStringToJson < ActiveRecord::Migration[6.0]
    def up
      # 1. Rename old column
      rename_column :vineyard_blocks, :assessment, :assessment_old

      # 2. Add new jsonb column
      add_column :vineyard_blocks, :assessment, :jsonb, default: {}

      # 3. Migrate data
      VineyardBlock.reset_column_information
      VineyardBlock.find_each do |block|
        next if block.assessment_old.blank?

        assessment_data = nil
        begin
          # Try JSON parse
          assessment_data = JSON.parse(block.assessment_old)
        rescue JSON::ParserError
          # Try to convert Ruby hash rocket to JSON
          begin
            json_str = block.assessment_old
              .gsub('=>', ':')
              .gsub(/([a-zA-Z_]+):/, '"\1":')
              .gsub('nil', 'null')
            assessment_data = JSON.parse(json_str)
          rescue
            puts "Could not parse assessment for VineyardBlock #{block.id}: #{block.assessment_old}"
            next
          end
        end

        if assessment_data.is_a?(Hash) && (assessment_data['text'] || assessment_data['status'])
          block.update_column(:assessment, assessment_data)
        end
      end

      # 4. Remove the old column
      remove_column :vineyard_blocks, :assessment_old
    end

    def down
      # Rollback: add back the old column (as string), drop new one
      add_column :vineyard_blocks, :assessment_old, :string
      remove_column :vineyard_blocks, :assessment
    end
end
