class NotificationSerializer < ActiveModel::Serializer
  attributes :id, :event_type, :title, :message, :action_url, :read_at, :read, :metadata, :created_at

  def read
    object.read?
  end
end
