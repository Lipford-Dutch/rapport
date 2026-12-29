require "test_helper"

# docs/DESIGN.md §1, §4, §7: every color comes from tokens.css, no font size under 13px, no transition: all.
class StylesheetsTest < ActiveSupport::TestCase
  test "no stylesheet but tokens.css holds a hex color" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      next if path.basename.to_s == "tokens.css"
      assert_no_match(/#\h{3,8}\b/, path.read, "#{path.basename} has a hex color")
    end
  end

  test "no stylesheet uses transition: all" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      assert_no_match(/transition\s*:\s*all\b/i, path.read, "#{path.basename} uses transition: all")
    end
  end

  test "no stylesheet declares a font size under 13px" do
    Rails.root.glob("app/assets/stylesheets/**/*.css").each do |path|
      path.read.scan(/font(?:-size)?\s*:[^;]*?\b(\d+(?:\.\d+)?)px\b/i) do |match|
        size = match.first.to_f
        assert_operator size, :>=, 13.0, "#{path.basename} declares a font size under 13px (#{size}px)"
      end
    end
  end

  test "every class a stylesheet names is used" do
    ruby = Rails.root.glob("app/{controllers,helpers,models,views}/**/*.{rb,erb}").map(&:read).join("\n")
    js = Rails.root.glob("app/javascript/**/*.js").map(&:read).join("\n")
    unused = Rails.root.glob("app/assets/stylesheets/**/*.css").flat_map do |path|
      unused_classes(path.read, ruby: ruby, js: js).map { |name| "#{path.basename}: .#{name}" }
    end
    assert_empty unused, "no page can show these; delete the rules"
  end

  test "the class check finds a rule nothing uses" do
    css = ".button--won { color: red }\n@media print { .button, .button--lost:hover { color: red } }"
    assert_equal %w[button--won button--lost], unused_classes(css, ruby: 'class="button"')
    assert_equal %w[button--won], unused_classes(css, ruby: 'class="button button--lost"', js: "add(`card--${kind}`)")
  end

  test "the class check reads only class selectors" do
    css = <<~CSS
      /* .gone { } */
      @import url("print.css");
      .link[href$=".pdf"], .link[href$='.doc'], .link:not([download=".zip"]) { background: url(icon.svg); margin: .5rem }
      .link::after { content: ".note {" }
    CSS
    assert_empty unused_classes(css, ruby: 'class="link"')
  end

  test "the class check accepts classes built in Ruby, ERB and JavaScript" do
    css = ".tag--hot { color: red }"
    assert_empty unused_classes(css, ruby: 'class: "tag--#{heat}"')
    assert_empty unused_classes(css, ruby: 'class="tag--<%= heat %>"')
    assert_empty unused_classes(css, js: "classList.add(`tag--${heat}`)")
    assert_empty unused_classes(css, js: 'classList.add("tag--" + heat)')
    assert_empty unused_classes(css, js: "classList.add(`${block}--hot`)")
    assert_empty unused_classes(css, js: "classList.add(block + '--hot')")
    assert_empty unused_classes(".is-open { color: red }", js: "classList.toggle(`is-${state}`)")
  end

  private
    # The classes in css that no source names whole or builds from a part.
    # Ruby builds ids such as "report-#{key}" too, so there only a "block--" start counts.
    def unused_classes(css, ruby: "", js: "")
      words = "#{ruby}\n#{js}".scan(/[\w-]+/).to_set
      starts = ruby.scan(/([\w-]+--)(?:\#\{|<%=)/).flatten + js.scan(/([\w-]+-)(?:\$\{|["'`]\s*\+)/).flatten
      ends = js.scan(/[}"'`](-[\w-]+)/).flatten

      selectors = css.gsub(%r{/\*.*?\*/}m, "").gsub(/"[^"]*"|'[^']*'/, "").gsub(/\[[^\]]*\]/, "")
      names = selectors.scan(/\.([a-z][\w-]*)(?=[^{};]*\{)/).flatten.uniq
      names.reject { |name| words.include?(name) || name.start_with?(*starts) || name.end_with?(*ends) }
    end
end
