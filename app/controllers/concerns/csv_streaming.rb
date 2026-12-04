# Streams a list as CSV a batch at a time (Rapport::Importer::Export).
module CsvStreaming
  extend ActiveSupport::Concern

  private
    def stream_csv(export, name)
      filename = "#{name}-#{Date.current.iso8601}.csv"
      headers["Content-Type"] = "text/csv; charset=utf-8"
      headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: filename)
      headers["Cache-Control"] = "no-store"
      headers["X-Accel-Buffering"] = "no"
      # Rack::ETag would read the whole body to hash it; a Last-Modified header skips that.
      headers["Last-Modified"] = Time.current.httpdate
      headers.delete("Content-Length")
      self.response_body = export.lines
    end
end
