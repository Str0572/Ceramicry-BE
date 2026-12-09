module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_actor

    def connect
      self.current_actor = find_verified_actor
    end

    private

    def find_verified_actor
      token = request.params[:token].presence || request.headers["Token"]&.split(" ")&.last
      reject_unauthorized_connection if token.blank?

      decoded = JwtToken.decode(token)
      if decoded[:user_id].present?
        account = Account.find_by(id: decoded[:user_id])
        return account if account&.status? && account.token_version == decoded[:tv].to_i
      end

      reject_unauthorized_connection
    rescue JWT::DecodeError, JWT::ExpiredSignature
      reject_unauthorized_connection
    end
  end
end
