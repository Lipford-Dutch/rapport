require "active_support"
require "active_support/number_helper"

module Rapport
  # How amounts are written: the workspace currency (Settings > General, stored
  # as WorkspaceSetting "currency") picks the symbol, separators and decimals.
  # It never converts a value; the REST API and MCP keep plain numbers.
  # Loaded before boot, so bin/rapport in remote mode formats without Rails.
  module Money
    SETTING_KEY = "currency".freeze
    DEFAULT = "USD".freeze
    NBSP = "\u00A0".freeze

    # Common currencies, each written the way its main market writes it.
    # format: %u the symbol, %n the number.
    CURRENCIES = {
      "USD" => { name: "US dollar", unit: "$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "EUR" => { name: "Euro", unit: "€", format: "%n#{NBSP}%u", separator: ",", delimiter: ".", precision: 2 },
      "GBP" => { name: "Pound sterling", unit: "£", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "CAD" => { name: "Canadian dollar", unit: "$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "AUD" => { name: "Australian dollar", unit: "$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "NZD" => { name: "New Zealand dollar", unit: "$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "CHF" => { name: "Swiss franc", unit: "CHF", format: "%u#{NBSP}%n", separator: ".", delimiter: "’", precision: 2 },
      "JPY" => { name: "Japanese yen", unit: "¥", format: "%u%n", separator: ".", delimiter: ",", precision: 0 },
      "SEK" => { name: "Swedish krona", unit: "kr", format: "%n#{NBSP}%u", separator: ",", delimiter: NBSP, precision: 2 },
      "NOK" => { name: "Norwegian krone", unit: "kr", format: "%u#{NBSP}%n", separator: ",", delimiter: NBSP, precision: 2 },
      "DKK" => { name: "Danish krone", unit: "kr.", format: "%n#{NBSP}%u", separator: ",", delimiter: ".", precision: 2 },
      "PLN" => { name: "Polish złoty", unit: "zł", format: "%n#{NBSP}%u", separator: ",", delimiter: NBSP, precision: 2 },
      "MXN" => { name: "Mexican peso", unit: "$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "BRL" => { name: "Brazilian real", unit: "R$", format: "%u#{NBSP}%n", separator: ",", delimiter: ".", precision: 2 },
      "INR" => { name: "Indian rupee", unit: "₹", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "ZAR" => { name: "South African rand", unit: "R", format: "%u#{NBSP}%n", separator: ",", delimiter: NBSP, precision: 2 },
      "SGD" => { name: "Singapore dollar", unit: "$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 },
      "HKD" => { name: "Hong Kong dollar", unit: "HK$", format: "%u%n", separator: ".", delimiter: ",", precision: 2 }
    }.freeze

    module_function

    def codes = CURRENCIES.keys

    def supported?(code) = CURRENCIES.key?(code.to_s)

    # The workspace currency: the stored ISO code, or USD when unset or unknown.
    def code
      stored = WorkspaceSetting.get(SETTING_KEY).to_s.upcase
      supported?(stored) ? stored : DEFAULT
    end

    # Stores the workspace currency; an unknown code raises ArgumentError.
    def code=(value)
      value = value.to_s.strip.upcase
      raise ArgumentError, "#{value.inspect} is not one of #{codes.join(', ')}" unless supported?(value)

      WorkspaceSetting.set(SETTING_KEY, value)
    end

    # "US dollar (USD)", for a picker.
    def label(code)
      "#{CURRENCIES.fetch(code)[:name]} (#{code})"
    end

    # Options for number_to_currency. precision: nil keeps the currency's own.
    def options(code = self.code, precision: nil)
      spec = CURRENCIES.fetch(code) { CURRENCIES.fetch(DEFAULT) }
      { unit: spec[:unit], format: spec[:format], negative_format: "-#{spec[:format]}",
        separator: spec[:separator], delimiter: spec[:delimiter],
        precision: precision.nil? ? spec[:precision] : [ precision, spec[:precision] ].min }
    end

    # An amount as text: "$4,200.00", "4.200,00 €", "¥4,200". nil is zero.
    def format(amount, code: self.code, precision: nil)
      ActiveSupport::NumberHelper.number_to_currency(amount || 0, options(code, precision: precision))
    end
  end
end
