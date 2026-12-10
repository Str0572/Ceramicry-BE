module Api
  class AddressesController < ApplicationController
    before_action :set_address, only: [ :show, :update, :destroy ]

    def index
      addresses = current_user.addresses.order(is_default: :desc, created_at: :desc)
      render_success(ActiveModelSerializers::SerializableResource.new(addresses, each_serializer: AddressSerializer).as_json)
    end

    def show
      render_success(AddressSerializer.new(@address))
    end

    def create
      first_address = !current_user.addresses.exists?
      address = current_user.addresses.build(address_params)
      address.is_default = true if first_address
      return render_record_errors(address) unless address.save

      render_success(AddressSerializer.new(address), message: "Address added successfully", status: :created)
    end

    def update
      return render_record_errors(@address) unless @address.update(address_params)

      render_success(AddressSerializer.new(@address), message: "Address updated successfully")
    end

    def destroy
      if Order.where(account_id: current_user.id).where("shipping_address_id = :id OR billing_address_id = :id", id: @address.id)
              .where.not(status: %w[delivered cancelled returned refunded rto_delivered]).exists?
        return render_error("This address is used by an order that is still in progress", code: "address_in_use")
      end

      @address.remove!
      render_success(nil, message: "Address deleted successfully")
    end

    private

    def set_address
      @address = current_user.addresses.find(params[:id])
    end

    def address_params
      params.require(:address).permit(
        :name, :phone, :address_line1, :address_line2, :city, :state, :pincode, :country,
        :address_type, :is_default, :gstin, :company_name
      )
    end
  end
end
