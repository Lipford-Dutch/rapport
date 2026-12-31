require "test_helper"

class ContentSecurityPolicyTest < ActionDispatch::IntegrationTest
  test "every page has a strict policy whose nonce is fresh and on each inline script" do
    sign_in_as(users(:owner))
    nonces = [ root_path, reports_path ].map do |path|
      get path
      policy = response.headers["Content-Security-Policy"]
      assert_match "default-src 'self'", policy
      assert_match "frame-ancestors 'none'", policy
      assert_no_match(/unsafe/, policy)
      nonce = policy[/script-src 'self' 'nonce-([^']+)'/, 1]
      assert nonce.present?
      inline = css_select("script:not([src])")
      assert_operator inline.size, :>=, 2
      inline.each { |script| assert_equal nonce, script["nonce"] }
      assert_select "head script", /rapport:theme/
      assert_select "[style]", 0
      nonce
    end
    assert_not_equal(*nonces)
  end

  test "the sign-in page sets the theme before it paints" do
    get new_session_path
    head = css_select("head").to_s
    assert_operator head.index("rapport:theme"), :<, head.index("stylesheet")
  end

  test "a downloaded file keeps its own sandbox policy" do
    sign_in_as(users(:owner))
    contacts(:jordan).files.attach(io: StringIO.new("hi"), filename: "a.txt", content_type: "text/plain")
    get contact_file_path(contacts(:jordan), contacts(:jordan).files.first)
    assert_equal "sandbox", response.headers["Content-Security-Policy"]
  end

  test "no view has an inline script of its own, which a Turbo visit would not run" do
    # In the head of every page, so a visit never brings in a new one.
    everywhere = %w[ theme_script press_script signed_in_script ]
    views = Rails.root.glob("app/views/**/*.erb").reject { |path| everywhere.include?(path.basename(".html.erb").to_s.delete_prefix("_")) }
    Rails.root.glob("app/views/layouts/{application,auth}.html.erb").each do |layout|
      everywhere.each { |script| assert_includes layout.read, %(render "shared/#{script}"), layout.basename.to_s }
    end
    offenders = views.select { |path| path.read.match?(/javascript_tag|<script/) }
    assert_empty offenders.map { |path| path.relative_path_from(Rails.root).to_s }
  end
end
