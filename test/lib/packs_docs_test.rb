require "test_helper"

class PacksDocsTest < ActiveSupport::TestCase
  test "every key the pack validator knows appears in docs/PACKS.md" do
    doc = Rails.root.join("docs/PACKS.md").read

    Rapport::Packs::Schema.all_documented_keys.each do |key|
      assert_match(/`#{Regexp.escape(key)}`/, doc, "Expected key `#{key}` to be documented in docs/PACKS.md")
    end
  end
end
