class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  SENSITIVE_RANSACK_ATTRIBUTES = %w[
    password_digest
    encrypted_password
    otp_pin
    otp_attempts
    otp_locked_until
    reset_password_token
    reset_password_sent_at
    token_version
    raw_order_response
    raw_courier_response
    raw_tracking_response
    raw_pickup_response
    request_summary
    response_summary
  ].freeze

  def self.ransackable_attributes(auth_object = nil)
    authorizable_ransackable_attributes - SENSITIVE_RANSACK_ATTRIBUTES
  end

  def self.ransackable_associations(auth_object = nil)
    authorizable_ransackable_associations
  end
end
