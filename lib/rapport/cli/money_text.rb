require "bigdecimal"
require_relative "../money"

module Rapport
  class CLI
    # Amounts as bin/rapport prints them, in the workspace currency: read from
    # the data folder, or in remote mode from the server's /api/v1/me. --json
    # output keeps plain numbers.
    module MoneyText
      module_function

      def code(cli)
        return Rapport::Money.code unless cli.remote?

        found = cli.remote_client.get("/api/v1/me").dig("instance", "currency").to_s
        Rapport::Money.supported?(found) ? found : Rapport::Money::DEFAULT
      rescue StandardError
        Rapport::Money::DEFAULT
      end

      # A formatter for one command's output: ->(amount) { "4.200,00 €" }.
      def formatter(cli)
        currency = code(cli)
        ->(amount) { Rapport::Money.format(amount.nil? || amount == "" ? 0 : BigDecimal(amount.to_s), code: currency) }
      end
    end
  end
end
