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
end
