require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "home page renders in the base layout" do
    get root_path
    assert_response :success
    assert_select "h1", "rapport is installed"
    assert_select "link[rel=manifest]"
  end

  test "web manifest points at the app icons" do
    get pwa_manifest_path(format: :json)
    assert_response :success
    srcs = JSON.parse(response.body)["icons"].map { |i| i["src"] }
    assert_includes srcs, "/icon-192.png"
    srcs.each { |src| assert Rails.public_path.join(src.delete_prefix("/")).file?, "missing #{src}" }
  end
end
