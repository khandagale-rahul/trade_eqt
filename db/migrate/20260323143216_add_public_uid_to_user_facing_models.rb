class AddPublicUidToUserFacingModels < ActiveRecord::Migration[8.1]
  TABLES = %i[ api_configurations instruments screeners strategies notifications users ].freeze

  def up
    TABLES.each do |table|
      add_column table, :public_uid, :string, limit: 16
    end

    TABLES.each do |table|
      model = table.to_s.classify.constantize
      model.find_each do |record|
        record.update_columns(public_uid: SecureRandom.hex(8))
      end
    end

    TABLES.each do |table|
      change_column_null table, :public_uid, false
      add_index table, :public_uid, unique: true
    end
  end

  def down
    TABLES.each do |table|
      remove_column table, :public_uid
    end
  end
end
