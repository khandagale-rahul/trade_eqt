class RemoveUnusedFieldsFromApiConfigurations < ActiveRecord::Migration[8.1]
  def change
    remove_column :api_configurations, :redirect_uri, :string
    remove_column :api_configurations, :postback_url, :string
  end
end
