require "test_helper"

class MoneyTest < ActiveSupport::TestCase
  NBSP = Rapport::Money::NBSP

  test "the workspace currency is USD until one is chosen" do
    assert_equal "USD", Rapport::Money.code
    assert_equal "$4,200.00", Rapport::Money.format(4200)
    assert_equal "$0.00", Rapport::Money.format(nil)
    assert_equal "-$12.50", Rapport::Money.format(-12.5)
  end

  test "each currency writes its own symbol, separators and decimals" do
    assert_equal "1.234.567,89#{NBSP}€", Rapport::Money.format(BigDecimal("1234567.89"), code: "EUR")
    assert_equal "£1,234.50", Rapport::Money.format(1234.5, code: "GBP")
    assert_equal "¥1,235", Rapport::Money.format(1234.5, code: "JPY")
    assert_equal "CHF#{NBSP}1’234.00", Rapport::Money.format(1234, code: "CHF")
    assert_equal "1#{NBSP}234,00#{NBSP}kr", Rapport::Money.format(1234, code: "SEK")
    assert_equal "R$#{NBSP}1.234,00", Rapport::Money.format(1234, code: "BRL")
    assert_equal "-1.234,00#{NBSP}€", Rapport::Money.format(-1234, code: "EUR")
  end

  test "a precision asks for fewer decimals, never more than the currency has" do
    assert_equal "$1,235", Rapport::Money.format(1234.5, code: "USD", precision: 0)
    assert_equal "¥1,235", Rapport::Money.format(1234.5, code: "JPY", precision: 2)
  end

  test "setting the currency stores the code and refuses one not on the list" do
    Rapport::Money.code = " eur "
    assert_equal "EUR", WorkspaceSetting.get("currency")
    assert_equal "EUR", Rapport::Money.code
    assert_equal "4.200,00#{NBSP}€", Rapport::Money.format(4200)

    assert_raises(ArgumentError) { Rapport::Money.code = "XYZ" }
    assert_equal "EUR", Rapport::Money.code
  end

  test "an unknown stored code falls back to USD" do
    WorkspaceSetting.set("currency", "XYZ")
    assert_equal "USD", Rapport::Money.code
  end

  test "every listed currency formats" do
    Rapport::Money.codes.each do |code|
      assert_match(/\d/, Rapport::Money.format(1, code: code), code)
      assert_match(/\(#{code}\)\z/, Rapport::Money.label(code))
    end
  end
end
