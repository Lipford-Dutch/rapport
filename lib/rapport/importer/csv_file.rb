require "csv"

module Rapport
  module Importer
    # A CSV file read as untrusted input: size and row caps, UTF-8 only (a BOM is
    # dropped), comma/semicolon/tab separator detected from the header line,
    # unique headers, and export formula-guard apostrophes removed. Rows keep
    # their spreadsheet line number: the header is line 1, the first data row
    # line 2. Fully blank rows are skipped.
    class CsvFile
      MAX_BYTES = 10 * 1024 * 1024
      MAX_ROWS = 50_000
      BOM = "\xEF\xBB\xBF".b
      FORMULA_GUARD = /\A'(?=[=+\-@\t\r])/
      SEPARATORS = {
        "," => "comma",
        ";" => "semicolon",
        "\t" => "tab"
      }.freeze

      Row = Data.define(:line, :values) do
        def [](header)
          values[header]
        end
      end

      class Error < StandardError; end

      attr_reader :headers, :rows, :col_sep

      def self.read(path)
        raise Error, "The file #{path} was not found." unless File.file?(path)
        raise Error, too_large_message if File.size(path) > MAX_BYTES

        parse(File.binread(path))
      end

      def self.parse(bytes)
        raise Error, too_large_message if bytes.bytesize > MAX_BYTES

        new(decode(bytes))
      end

      def self.decode(bytes)
        text = bytes.b
        text = text.byteslice(BOM.bytesize..) if text.start_with?(BOM)
        text = text.force_encoding(Encoding::UTF_8)
        unless text.valid_encoding?
          raise Error, "The file is not UTF-8. Save it as \"CSV UTF-8\" and upload it again."
        end
        raise Error, "The file holds binary data, not CSV text." if text.include?("\u0000")

        text
      end

      def self.too_large_message
        "The file is larger than #{MAX_BYTES / 1024 / 1024} MB. Split it into smaller files."
      end

      def initialize(text)
        @col_sep = detect_col_sep(text)
        table = CSV.parse(text, col_sep: @col_sep, liberal_parsing: false)
        raise Error, "The file is empty." if table.empty?

        @headers = unique_headers(table.first)
        data = table.drop(1)
        if data.size > MAX_ROWS
          raise Error, "The file has #{data.size} rows; the limit is #{MAX_ROWS}. Split it into smaller files."
        end

        @rows = data.each_with_index.filter_map do |cells, index|
          next if cells.all? { |c| c.to_s.strip.empty? }

          Row.new(line: index + 2, values: @headers.each_with_index.to_h { |h, i| [ h, clean_cell(cells[i]) ] })
        end
      rescue CSV::MalformedCSVError => e
        raise Error, "The file is not valid CSV: #{e.message}"
      end

      def separator_name
        SEPARATORS.fetch(@col_sep, "comma")
      end

      def sample(count = 3)
        rows.first(count)
      end

      private
        def detect_col_sep(text)
          header_line = text.each_line.first.to_s
          counts = SEPARATORS.transform_values { 0 }
          in_quotes = false
          header_line.each_char do |ch|
            if ch == '"'
              in_quotes = !in_quotes
            elsif !in_quotes && counts.key?(ch)
              counts[ch] += 1
            end
          end
          best, count = counts.max_by { |_, n| n }
          count.positive? ? best : ","
        end

        def clean_cell(cell)
          return nil if cell.nil?

          cell.strip.sub(FORMULA_GUARD, "")
        end

        def unique_headers(raw)
          seen = Hash.new(0)
          raw.each_with_index.map do |header, index|
            name = header.to_s.strip
            name = "Column #{index + 1}" if name.empty?
            seen[name] += 1
            seen[name] > 1 ? "#{name} (#{seen[name]})" : name
          end
        end
    end
  end
end
