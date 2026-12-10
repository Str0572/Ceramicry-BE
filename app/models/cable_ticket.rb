# Signed, 60-second ticket used only to open the ActionCable WebSocket.
class CableTicket
  TTL = 60.seconds
  PURPOSE = :cable_ticket

  def self.verifier
    Rails.application.message_verifier(PURPOSE)
  end

  def self.issue(account)
    verifier.generate({ "account_id" => account.id, "tv" => account.token_version }, expires_in: TTL, purpose: PURPOSE)
  end

  def self.resolve(ticket)
    return nil if ticket.blank?

    data = verifier.verified(ticket.to_s, purpose: PURPOSE)
    return nil unless data.is_a?(Hash)

    account = Account.find_by(id: data["account_id"])
    return nil unless account&.active_session_allowed?
    return nil unless account.token_version == data["tv"].to_i

    account
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    nil
  end
end
