require "test_helper"

# app/javascript/controllers/index.js registers every controller by hand (see
# the note there). This keeps the list and the folder in step.
class JavascriptControllersTest < ActiveSupport::TestCase
  CONTROLLERS = Rails.root.join("app/javascript/controllers")

  test "every controller file is imported and registered under its dashed name" do
    index = CONTROLLERS.join("index.js").read
    files = CONTROLLERS.glob("*_controller.js").map { |path| path.basename(".js").to_s }
    assert_operator files.size, :>, 0

    files.each do |file|
      identifier = file.delete_suffix("_controller").tr("_", "-")
      assert_match %r{from "controllers/#{file}"}, index, "#{file}.js is not imported in controllers/index.js"
      assert_match(/application\.register\("#{identifier}", \w+\)/, index, "#{identifier} is not registered in controllers/index.js")
    end
    assert_equal files.size, index.scan("application.register(").size, "controllers/index.js registers a controller that has no file"
  end

  test "controllers are not loaded lazily" do
    assert_no_match(/LoadControllersFrom|import\(/, CONTROLLERS.join("index.js").read)
  end

  # The desktop app's web view on a Mac answers the browser's own questions
  # "no" without showing them. app/javascript/confirm.js asks instead.
  test "no page asks with the browser's own dialogs" do
    files = Rails.root.glob("app/{javascript,views,helpers}/**/*.{js,erb,rb}")
    asking = files.select { |path| path.read.match?(/\b(confirm|alert|prompt)\s*\(/) }
    assert_empty asking.map { |path| path.relative_path_from(Rails.root).to_s }
  end
end
