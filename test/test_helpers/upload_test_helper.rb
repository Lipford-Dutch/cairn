# Uploads and formatted text for tests: a file uploaded the way the editor
# does it (Upload.start, then the bytes), and the HTML that embeds a file or
# mentions a member.
module UploadTestHelper
  def upload_file(name, by:, content_type: nil)
    path = file_fixture(name)
    bytes = File.binread(path)
    blob = Upload.start(by: by, filename: name, byte_size: bytes.bytesize,
      checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: content_type || Marcel::MimeType.for(name: name))
    blob.upload_without_unfurling(StringIO.new(bytes))
    blob
  end

  def embed(blob)
    %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
  end

  def mention(member)
    %(<action-text-attachment sgid="#{member.attachable_sgid}" content-type="application/vnd.cairn.mention"></action-text-attachment>)
  end

  def file_url(blob)
    Rails.application.routes.url_helpers.rails_service_blob_path(blob.signed_id, blob.filename.to_s)
  end
end
