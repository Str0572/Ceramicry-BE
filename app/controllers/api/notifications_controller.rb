module Api
  class NotificationsController < ApplicationController
    def index
      notifications = current_user.notifications
                                  .recent
                                  .page(params[:page])
                                  .per([[params.fetch(:per_page, 20).to_i, 1].max, 50].min)

      render json: {
        success: true,
        unread_count: current_user.notifications.unread.count,
        data: ActiveModelSerializers::SerializableResource.new(notifications, each_serializer: NotificationSerializer),
        pagination: {
          current_page: notifications.current_page,
          total_pages: notifications.total_pages,
          total_count: notifications.total_count,
          per_page: notifications.limit_value
        }
      }, status: :ok
    end

    def mark_read
      notification = current_user.notifications.find(params[:id])
      notification.mark_read!
      render json: {
        success: true,
        unread_count: current_user.notifications.unread.count,
        data: NotificationSerializer.new(notification).serializable_hash
      }, status: :ok
    end

    def mark_all_read
      current_user.notifications.unread.update_all(read_at: Time.current, updated_at: Time.current)
      render json: {
        success: true,
        unread_count: 0,
        message: "All notifications marked as read"
      }, status: :ok
    end

    def destroy
      notification = current_user.notifications.find(params[:id])
      notification.destroy!
      render json: {
        success: true,
        unread_count: current_user.notifications.unread.count,
        message: "Notification deleted"
      }, status: :ok
    end

    def preferences
      pref = NotificationPreference.for_account(current_user)
      render json: {
        success: true,
        data: pref.slice(
          :in_app_enabled, :email_enabled, :push_enabled,
          :order_updates, :payment_updates, :delivery_updates, :support_updates, :promotional_opt_in
        )
      }, status: :ok
    end

    def update_preferences
      pref = NotificationPreference.for_account(current_user)
      if pref.update(preference_params)
        render json: {
          success: true,
          data: pref.slice(
            :in_app_enabled, :email_enabled, :push_enabled,
            :order_updates, :payment_updates, :delivery_updates, :support_updates, :promotional_opt_in
          ),
          message: "Notification preferences updated"
        }, status: :ok
      else
        render json: { success: false, errors: pref.errors.full_messages }, status: :unprocessable_entity
      end
    end

    private

    def preference_params
      params.permit(
        :in_app_enabled, :email_enabled, :push_enabled,
        :order_updates, :payment_updates, :delivery_updates, :support_updates, :promotional_opt_in
      )
    end
  end
end
