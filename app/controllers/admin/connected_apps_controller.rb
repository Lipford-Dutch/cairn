# The owner's Connected apps screen (Link v1, SPEC §2, §5, §6): make a
# pairing code for another app, or pair with one by its address and code;
# see each connection's state and what each side granted; pause, resume,
# disconnect, forget locally (on a restored copy), and remove a disconnected
# one. Owner only; empty, it names no other app.
module Admin
  class ConnectedAppsController < ApplicationController
    before_action :require_owner
    before_action :set_connection, only: %i[ pause resume disconnect forget destroy ]

    def index
      @connections = Link::Connection.newest_first
      @templates = Project.templates.by_name
      @code = session.delete(:link_pairing_code)
      @origin = Link.origin(request)
    end

    def pairing_code
      _code, plaintext = Link::PairingCode.mint!(by: Current.member, scopes: params[:scopes],
        allow_private: params[:allow_private], template_ids: params[:template_ids])
      session[:link_pairing_code] = plaintext
      redirect_to connected_apps_path, notice: "Pairing code made. It works once, for ten minutes.", status: :see_other
    end

    def connect
      connection = Link::Pairing.new(origin: Link.origin(request)).connect!(by: Current.member, peer_origin: params[:peer_origin],
        code: params[:code], scopes: params[:scopes], allow_private: params[:allow_private], template_ids: params[:template_ids])
      redirect_to connected_apps_path, notice: "Connected to #{connection.name} at #{connection.peer_origin}.", status: :see_other
    rescue Link::Pairing::Failed => error
      redirect_to connected_apps_path, alert: error.message, status: :see_other
    end

    def pause
      @connection.pause!(by: Current.member)
      redirect_to connected_apps_path, notice: "Paused #{@connection.name}.", status: :see_other
    end

    def resume
      problem = @connection.resume!(by: Current.member)
      redirect_to connected_apps_path, status: :see_other,
        **(problem ? { alert: problem } : { notice: "Resumed #{@connection.name}." })
    end

    def disconnect
      @connection.disconnect!(by: Current.member)
      redirect_to connected_apps_path, notice: "Disconnected #{@connection.name}.", status: :see_other
    end

    def forget
      @connection.forget_locally!(by: Current.member)
      redirect_to connected_apps_path, notice: "Forgot #{@connection.name} here, without telling it.", status: :see_other
    end

    def destroy
      @connection.remove!(by: Current.member)
      redirect_to connected_apps_path, notice: "Removed #{@connection.name}.", status: :see_other
    end

    private
      def set_connection
        @connection = Link::Connection.find(params[:id])
      end
  end
end
