require "digest"

class ShipmentTrackingEvent < ApplicationRecord
  SOURCES = %w[webhook polling manual].freeze

  belongs_to :order
  belongs_to :shiprocket_shipment

  validates :sr_status, :event_time, :event_fingerprint, presence: true
  validates :event_fingerprint, uniqueness: { scope: :shiprocket_shipment_id }
  validates :source, inclusion: { in: SOURCES }

  scope :chronological, -> { order(event_time: :asc, id: :asc) }
  scope :recent, -> { order(event_time: :desc, id: :desc) }

  def self.fingerprint_for(awb_code:, sr_status:, event_time:, location: nil)
    ts = event_time.respond_to?(:utc) ? event_time.utc.strftime("%Y-%m-%dT%H:%M:%S") : event_time.to_s
    Digest::SHA256.hexdigest("#{awb_code}|#{sr_status.to_s.strip.downcase}|#{ts}|#{location.to_s.strip.downcase}")
  end

  def self.record_event!(order:, shiprocket_shipment:, awb_code:, sr_status:, sr_status_code: nil, normalized_status: nil, description: nil, location: nil, event_time: Time.current, source: "webhook", raw_payload: {})
    parsed_time = parse_event_time(event_time)
    fp = fingerprint_for(awb_code: awb_code, sr_status: sr_status, event_time: parsed_time, location: location)

    existing = find_by(shiprocket_shipment_id: shiprocket_shipment.id, event_fingerprint: fp)
    return existing if existing

    create!(
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      awb_code: awb_code,
      sr_status_code: sr_status_code.presence&.to_s,
      sr_status: sr_status.to_s.strip,
      normalized_status: normalized_status.presence,
      description: description.presence || sr_status.to_s.strip,
      location: location.presence,
      event_time: parsed_time,
      event_fingerprint: fp,
      source: source,
      raw_payload: raw_payload || {}
    )
  rescue ActiveRecord::RecordNotUnique
    find_by(shiprocket_shipment_id: shiprocket_shipment.id, event_fingerprint: fp)
  end

  def self.parse_event_time(val)
    return Time.current if val.blank?
    return val if val.is_a?(Time) || val.is_a?(ActiveSupport::TimeWithZone)

    Time.zone.parse(val.to_s) || Time.current
  rescue ArgumentError
    Time.current
  end
end
