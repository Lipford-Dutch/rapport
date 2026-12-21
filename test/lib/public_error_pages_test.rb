require "test_helper"

# The static pages the server falls back on carry rapport's mark, plain words
# and a link to the start page, in both colour schemes, with nothing fetched.
class PublicErrorPagesTest < ActiveSupport::TestCase
  PAGES = %w[400.html 404.html 422.html 500.html 406-unsupported-browser.html].freeze

  PAGES.each do |name|
    test "#{name} is rapport's own page" do
      html = Rails.root.join("public", name).read
      assert_includes html, "<span>rapport</span>"
      assert_includes html, 'viewBox="0 0 32 32"'
      assert_includes html, '<a class="button" href="/">Go to rapport</a>'
      assert_includes html, "@media (prefers-color-scheme: dark)"
      assert_match(/<h1>[A-Z][^<]+<\/h1>/, html)
      assert_no_match(/(src|href)="(https?:)?\/\/|url\(|@import|<script|<link/, html)
      assert_no_match(/Rails|Ruby on Rails/, html)
    end
  end
end
