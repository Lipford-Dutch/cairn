# Run by test/integration/production_settings_test.rb with
# `bin/rails runner -e production`: requests made the way cloudflared makes
# them (from 127.0.0.1, Host the public name, CF-Connecting-IP the visitor),
# answered by the production app. Prints what it saw as JSON.
require "json"

Member.add!(name: "Probe Owner", email_address: "probe@example.org", password: "probe-password-1", password_confirmation: "probe-password-1")
app = Rack::MockRequest.new(Rails.application)
tunnel = { "REMOTE_ADDR" => "127.0.0.1", "HTTP_HOST" => "cairn.example.org", "HTTP_X_FORWARDED_PROTO" => "https",
  "HTTP_CF_CONNECTING_IP" => "203.0.113.5" }
cookies = ->(response) { Array(response.headers["set-cookie"]).flat_map { |c| c.split("\n") } }

page = app.get("http://cairn.example.org/session/new", tunnel)
token = page.body[/name="authenticity_token" value="([^"]+)"/, 1]
jar = cookies.(page).map { |c| c.split(";").first }.join("; ")
signed_in = app.post("http://cairn.example.org/session", tunnel.merge("HTTP_COOKIE" => jar,
  params: { authenticity_token: token, email_address: "probe@example.org", password: "probe-password-1" }))

manifest = app.get("http://cairn.example.org/manifest.json", tunnel)
worker = app.get("http://cairn.example.org/service-worker.js", tunnel)
icon = app.get("http://cairn.example.org/icon.png", tunnel)

puts JSON.generate(
  manifest: [ manifest.status, manifest.headers["content-type"], JSON.parse(manifest.body).values_at("start_url", "scope", "display") ],
  service_worker: [ worker.status, worker.headers["content-type"], worker.headers["content-security-policy"].to_s, worker.body.include?("showNotification") ],
  icon: [ icon.status, icon.headers["content-type"] ],
  sign_in_page: page.status,
  hsts: page.headers["strict-transport-security"],
  page_cookies: cookies.(page),
  signed_in: signed_in.status,
  session_cookie: cookies.(signed_in).find { |c| c.start_with?("cairn_session_id=") },
  session_ip: Session.last&.ip_address,
  other_host: app.get("http://evil.example/session/new", tunnel.merge("HTTP_HOST" => "evil.example")).status,
  health_on_localhost: app.get("http://localhost:3000/up", "REMOTE_ADDR" => "127.0.0.1").status
)
