require "test_helper"

# The installed web app (M10): the manifest and service worker are served to
# anyone, from Cairn itself, under the same Content-Security-Policy as pages.
class PwaTest < ActionDispatch::IntegrationTest
  test "the manifest describes an installable app" do
    get pwa_manifest_path(format: :json)
    assert_response :success
    manifest = JSON.parse(response.body)
    assert_equal [ "Cairn", "/", "standalone" ], manifest.values_at("name", "start_url", "display")
    assert_equal "#166534", manifest["theme_color"]
    manifest["icons"].each { |icon| assert Rails.public_path.join(icon["src"].delete_prefix("/")).file?, "#{icon["src"]} is missing" }
    assert manifest["icons"].any? { |icon| icon["sizes"] == "512x512" }
  end

  test "the service worker is served from the site root, with the page policy" do
    get pwa_service_worker_path(format: :js)
    assert_response :success
    assert_match "text/javascript", response.media_type
    assert_includes response.body, 'addEventListener("push"'
    assert_includes response.body, 'addEventListener("notificationclick"'
    assert_match(/default-src 'self'/, response.headers["Content-Security-Policy"])
  end

  test "pages link the manifest and the policy names no other site" do
    sign_in_as members(:person)
    get root_path
    assert_select "link[rel=manifest][href='/manifest.json']"
    policy = response.headers["Content-Security-Policy"]
    assert_no_match(%r{https?://}, policy, "nothing may load from another site")
  end
end
