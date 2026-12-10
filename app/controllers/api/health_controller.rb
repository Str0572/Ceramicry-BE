module Api
  class HealthController < ApplicationController
    skip_before_action :authenticate_request

    # Public callers only learn whether the API is up. Detailed checks need the
    # HEALTH_CHECK_TOKEN (sent as X-Health-Token) so internals are not exposed.
    def show
      db_ok = begin
        ActiveRecord::Base.connection.select_value("SELECT 1").to_i == 1
      rescue StandardError
        false
      end

      body = { status: db_ok ? "healthy" : "degraded", timestamp: Time.current.iso8601 }
      body[:checks] = detailed_checks(db_ok) if detail_authorized?

      render json: { success: db_ok, data: body }, status: db_ok ? :ok : :service_unavailable
    end

    private

    def detail_authorized?
      expected = ENV["HEALTH_CHECK_TOKEN"].to_s
      provided = request.headers["X-Health-Token"].to_s
      expected.present? && provided.bytesize == expected.bytesize && ActiveSupport::SecurityUtils.secure_compare(provided, expected)
    end

    def detailed_checks(db_ok)
      cache_ok = begin
        Rails.cache.write("healthcheck/ping", "ok", expires_in: 10.seconds)
        Rails.cache.read("healthcheck/ping") == "ok"
      rescue StandardError
        false
      end

      {
        database: db_ok ? "ok" : "error",
        cache: cache_ok ? "ok" : "degraded",
        failed_jobs: (SolidQueue::FailedExecution.count rescue 0),
        cashfree_configured: ENV["CASHFREE_APP_ID"].present? && ENV["CASHFREE_SECRET_KEY"].present?,
        shiprocket_configured: ENV["SHIPROCKET_EMAIL"].present? && ENV["SHIPROCKET_PASSWORD"].present?
      }
    end
  end
end
