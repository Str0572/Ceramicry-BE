# Be sure to restart your server when you modify this file.

# Avoid CORS issues when API is called from the frontend app.
# Handle Cross-Origin Resource Sharing (CORS) in order to accept cross-origin Ajax requests.

# Read more: https://github.com/cyu/rack-cors

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    allowed_origins = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
                         .split(",")
                         .map(&:strip)
                         .reject(&:empty?)

    origins(*allowed_origins)

    resource "*",
      headers: :any,
      expose: [ "Authorization", "Token", "X-Request-Id" ],
      methods: [ :get, :post, :put, :patch, :delete, :options, :head ]
  end
end
