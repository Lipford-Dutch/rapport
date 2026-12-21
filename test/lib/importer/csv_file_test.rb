require "test_helper"

class Rapport::Importer::CsvFileTest < ActiveSupport::TestCase
  CsvFile = Rapport::Importer::CsvFile

  test "reads headers and rows with spreadsheet line numbers, skipping blank rows" do
    file = CsvFile.parse("\xEF\xBB\xBFName,Email\nA,a@x.example\n,\nB,b@x.example\n")
    assert_equal %w[Name Email], file.headers
    assert_equal [ 2, 4 ], file.rows.map(&:line)
    assert_equal "B", file.rows.last["Name"]
  end

  test "names blank headers and makes duplicate headers unique" do
    file = CsvFile.parse("Email,,Email\n1,2,3\n")
    assert_equal [ "Email", "Column 2", "Email (2)" ], file.headers
  end

  test "rejects other encodings, binary data, bad CSV, empty and missing files" do
    error = assert_raises(CsvFile::Error) { CsvFile.parse("Name\nJos\xE9\n".b) }
    assert_match "not UTF-8", error.message
    assert_raises(CsvFile::Error) { CsvFile.parse("Name\n\u0000\n") }
    assert_match "not valid CSV", assert_raises(CsvFile::Error) { CsvFile.parse("a,b\n\"x,y\n") }.message
    assert_match "empty", assert_raises(CsvFile::Error) { CsvFile.parse("") }.message
    assert_match "not found", assert_raises(CsvFile::Error) { CsvFile.read("/nonexistent/file.csv") }.message
  end

  test "enforces the size and row caps" do
    assert_match "larger than 10 MB", assert_raises(CsvFile::Error) { CsvFile.parse("a" * (CsvFile::MAX_BYTES + 1)) }.message
    rows = "n\n" + ("x\n" * (CsvFile::MAX_ROWS + 1))
    assert_match "the limit is 50000", assert_raises(CsvFile::Error) { CsvFile.parse(rows) }.message
  end

  test "strips the export formula guard apostrophe without touching ordinary leading apostrophes" do
    csv = "A,B,C,D,E,F,G,H\n\"'=SUM(A1)\",\"'+1 555 0100\",\"'-5\",\"'@cmd\",\"'\tx\",\"'\rx\",\"'O'Brien\",\"''+1\"\n"
    row = CsvFile.parse(csv).rows.first
    assert_equal "=SUM(A1)", row["A"]
    assert_equal "+1 555 0100", row["B"]
    assert_equal "-5", row["C"]
    assert_equal "@cmd", row["D"]
    assert_equal "\tx", row["E"]
    assert_equal "\rx", row["F"]
    assert_equal "'O'Brien", row["G"]
    assert_equal "''+1", row["H"]
  end

  test "detects comma, semicolon and tab separators from the header line" do
    comma = CsvFile.parse("First name,Last name,Email\nAda,Lovelace,ada@x.example\n")
    assert_equal ",", comma.col_sep
    assert_equal "comma", comma.separator_name

    semi = CsvFile.parse("\"Name, Full\";Email;Phone\n\"Lovelace, Ada\";ada@x.example;+1 555 0100\n")
    assert_equal ";", semi.col_sep
    assert_equal "semicolon", semi.separator_name
    assert_equal [ "Name, Full", "Email", "Phone" ], semi.headers
    assert_equal "Lovelace, Ada", semi.rows.first["Name, Full"]

    tab = CsvFile.parse("First name\tLast name\tEmail\nAda\tLovelace\tada@x.example\n")
    assert_equal "\t", tab.col_sep
    assert_equal "tab", tab.separator_name
    assert_equal %w[First\ name Last\ name Email], tab.headers
    assert_equal "Lovelace", tab.rows.first["Last name"]
  end
end
