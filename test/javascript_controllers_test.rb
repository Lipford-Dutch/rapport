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
end
