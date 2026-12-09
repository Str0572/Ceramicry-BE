class ShiprocketIntegrationLog < ApplicationRecord
  REDACTED_KEYS = %w[password token authorization secret api_key x-api-key].freeze

  belongs_to :order, optional: true
  belongs_to :shiprocket_shipment, optional: true

  validates :operation, :endpoint, :http_method, presence: true

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  scope :failures, -> { where(success: false) }

  def self.sanitize_payload(obj)
    case obj
    when Hash
      obj.each_with_object({}) do |(k, v), acc|
        key_str = k.to_s.downcase
        acc[k.to_s] = REDACTED_KEYS.any? { |rk| key_str.include?(rk) } ? "[REDACTED]" : sanitize_payload(v)
      end
    when Array
      obj.first(25).map { |item| sanitize_payload(item) }
    else
      obj
    end
  end
end
