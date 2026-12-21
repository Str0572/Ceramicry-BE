class AddGtmContainerIdToBusinessSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :business_settings, :gtm_container_id, :string
  end
end
