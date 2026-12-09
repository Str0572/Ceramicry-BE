class OrderActivity < ApplicationRecord
  belongs_to :order
  belongs_to :actor, polymorphic: true, optional: true

  validates :activity_type, :description, presence: true

  scope :recent, -> { order(created_at: :desc) }
  scope :customer_visible, -> { where(visible_to_customer: true) }

  def actor_name
    return "System" unless actor
    actor.try(:full_name) || actor.try(:email) || "System"
  end
end
