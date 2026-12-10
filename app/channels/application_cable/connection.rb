module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      set_current_user || reject_unauthorized_connection
    end

    private
      def set_current_user
        session, = Session.from_cookies(cookies.signed)
        self.current_user = session.user if session&.user&.active?
      end
  end
end
