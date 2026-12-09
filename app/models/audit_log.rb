class AuditLog < ApplicationRecord
  belongs_to :actor, polymorphic: true, optional: true

  validates :action, :resource_type, presence: true

  scope :recent, -> { order(created_at: :desc) }

  before_update { raise ActiveRecord::ReadOnlyRecord, "AuditLog records are immutable" }
  before_destroy { raise ActiveRecord::ReadOnlyRecord, "AuditLog records cannot be deleted" }

  def self.record!(action:, resource:, actor: nil, before_data: {}, after_data: {}, ip_address: nil, request_id: nil)
    create!(
      actor: actor,
      actor_label: actor ? (actor.try(:email) || actor.try(:full_name) || "#{actor.class.name}##{actor.id}") : "System",
      action: action.to_s,
      resource_type: resource.is_a?(Class) ? resource.name : resource.class.name,
      resource_id: resource.respond_to?(:id) ? resource.id.to_s : nil,
      before_data: before_data || {},
      after_data: after_data || {},
      ip_address: ip_address,
      request_id: request_id,
      created_at: Time.current
    )
  rescue => e
    Rails.logger.error("[AuditLog] failed: #{e.message}")
    nil
  end
end
