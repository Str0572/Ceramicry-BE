module Api
  class NotificationsController < ApplicationController
    PREF_FIELDS = %i[in_app_enabled email_enabled push_enabled order_updates payment_updates delivery_updates support_updates promotional_opt_in].freeze

    def index
      notifications = current_user.notifications.recent.page(params[:page]).per(per_page_param(20, 50))
      render_success(
        ActiveModelSerializers::SerializableResource.new(notifications, each_serializer: NotificationSerializer).as_json,
        meta: pagination_meta(notifications).merge(unread_count: current_user.notifications.unread.count)
      )
    end

    def mark_read
      notification = current_user.notifications.find(params[:id])
      notification.mark_read!
      render_success(NotificationSerializer.new(notification), meta: { unread_count: current_user.notifications.unread.count })
    end

    def mark_all_read
      current_user.notifications.unread.update_all(read_at: Time.current, updated_at: Time.current)
      render_success(nil, message: "All notifications marked as read", meta: { unread_count: 0 })
    end

    def destroy
      current_user.notifications.find(params[:id]).destroy!
      render_success(nil, message: "Notification deleted", meta: { unread_count: current_user.notifications.unread.count })
    end

    def preferences
      render_success(NotificationPreference.for_account(current_user).slice(*PREF_FIELDS))
    end

    def update_preferences
      pref = NotificationPreference.for_account(current_user)
      return render_record_errors(pref) unless pref.update(params.permit(*PREF_FIELDS))

      render_success(pref.slice(*PREF_FIELDS), message: "Notification preferences updated")
    end
  end
end
