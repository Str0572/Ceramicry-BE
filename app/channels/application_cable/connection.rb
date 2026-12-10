module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_actor

    def connect
      self.current_actor = CableTicket.resolve(request.params[:ticket]) || reject_unauthorized_connection
    end
  end
end
