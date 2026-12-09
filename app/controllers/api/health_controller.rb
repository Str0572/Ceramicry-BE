module Api
  class HealthController < ApplicationController
    skip_before_action :authenticate_request

    def show
      db_ok = ActiveRecord::Base.connection.active?
      cache_ok = begin
        Rails.cache.write("healthcheck/ping", "ok", expires_in: 10.seconds)
        Rails.cache.read("healthcheck/ping") == "ok"
      rescue
        false
      end
      failed_jobs = SolidQueue::FailedExecution.count rescue 0

      render json: {
        success: db_ok,
        status: db_ok ? "healthy" : "degraded",
        checks: {
          database: db_ok ? "ok" : "error",
          cache: cache_ok ? "ok" : "degraded",
          failed_jobs: failed_jobs,
          cashfree_configured: ENV["CASHFREE_APP_ID"].present? && ENV["CASHFREE_SECRET_KEY"].present?,
          shiprocket_configured: ENV["SHIPROCKET_EMAIL"].present? && ENV["SHIPROCKET_PASSWORD"].present?
        },
        timestamp: Time.current.iso8601
      }, status: db_ok ? :ok : :service_unavailable
    end
  end
end
