ENV["RAILS_ENV"] ||= "test"
if ENV["DB_USERNAME"].blank? && File.exist?(File.expand_path("../.env.development", __dir__))
  File.readlines(File.expand_path("../.env.development", __dir__)).each do |line|
    next if line.strip.empty? || line.strip.start_with?("#")
    key, val = line.strip.split("=", 2)
    ENV[key] ||= val if key && val && key.start_with?("DB_")
  end
end
require_relative "../config/environment"
require "rails/test_help"

Rails.application.routes.default_url_options = { host: "localhost", port: 3000 }

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors, with: :threads)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    setup do
      Rack::Attack.cache.store.clear if defined?(Rack::Attack)
    end

    # Add more helper methods to be used by all tests here...
  end
end
