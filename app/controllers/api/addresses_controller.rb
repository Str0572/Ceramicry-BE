module Api
  class AddressesController < ApplicationController
    before_action :authorize_account_scope
    before_action :set_address, only: [:show, :update, :destroy]

    def index
      addresses = current_user.addresses.order(is_default: :desc, created_at: :desc)
      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(addresses, each_serializer: AddressSerializer),
        message: addresses.any? ? "Address list fetched successfully" : "No addresses found"
      }, status: :ok
    end

    def show
      render json: {
        success: true,
        data: AddressSerializer.new(@address),
        message: "Address details fetched successfully"
      }, status: :ok
    end

    def create
      address = current_user.addresses.build(address_params)

      Address.transaction do
        current_user.addresses.update_all(is_default: false) if address.is_default
        unless address.save
          return render json: { success: false, errors: address.errors.full_messages }, status: :unprocessable_entity
        end
      end

      render json: {
        success: true,
        data: AddressSerializer.new(address),
        message: "Address added successfully"
      }, status: :created
    end

    def update
      make_default = ActiveModel::Type::Boolean.new.cast(address_params[:is_default])

      Address.transaction do
        current_user.addresses.where.not(id: @address.id).update_all(is_default: false) if make_default
        unless @address.update(address_params)
          return render json: { success: false, errors: @address.errors.full_messages }, status: :unprocessable_entity
        end
      end

      render json: {
        success: true,
        data: AddressSerializer.new(@address),
        message: "Address updated successfully"
      }, status: :ok
    end

    def destroy
      @address.destroy!
      render json: {
        success: true,
        message: "Address deleted successfully"
      }, status: :ok
    end

    private

    def authorize_account_scope
      return if params[:account_id].blank? || params[:account_id].to_i == current_user.id

      render json: { success: false, errors: ["You are not authorized to access these addresses"] }, status: :forbidden
    end

    def set_address
      @address = current_user.addresses.find(params[:id])
    end

    def address_params
      params.require(:address).permit(
        :name, :phone, :address_line1, :address_line2,
        :city, :state, :pincode, :country, :address_type, :is_default
      )
    end
  end
end
