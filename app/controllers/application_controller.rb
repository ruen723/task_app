require "ipaddr"

class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private

  def rate_limit_client_ip
    return request.remote_ip unless Rails.env.production? && ENV["RATE_LIMIT_USE_RAILWAY_CLIENT_IP"] == "1"

    address = request.headers["X-Real-IP"].to_s
    # IPAddr also accepts CIDR notation and zone IDs. Only accept a single IP literal here.
    return "invalid-railway-client-ip" unless address.match?(/\A[0-9a-f:.]+\z/i)

    ip = IPAddr.new(address)
    ip = ip.native if ip.ipv4_mapped?
    ip.to_s
  rescue IPAddr::InvalidAddressError
    "invalid-railway-client-ip"
  end
end
