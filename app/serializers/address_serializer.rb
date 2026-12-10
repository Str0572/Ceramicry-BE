class AddressSerializer < ActiveModel::Serializer
  attributes :id, :name, :phone, :address_line1, :address_line2, :city, :state, :state_code, :pincode, :country,
             :address_type, :is_default, :gstin, :company_name
end
