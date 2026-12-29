module UploadTestHelper
  def upload(name, content_type = nil)
    path = file_fixture(name)
    { io: path.open, filename: path.basename.to_s, content_type: content_type }.compact
  end
end
