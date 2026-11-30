# How a stored file is sent back. Only common raster images are shown in the
# browser, and only when their first bytes agree with their declared type.
# Everything else, HTML, SVG and PDF included, goes out as a download of
# application/octet-stream, so nothing uploaded runs in Cairn's origin.
class Upload::Serving
  INLINE_TYPES = %w[ image/png image/jpeg image/gif image/webp ].freeze

  # Sent with every file: no sniffing, and a sandbox with nothing allowed in
  # case a browser ever renders one as a page.
  HEADERS = {
    "X-Content-Type-Options" => "nosniff",
    "Content-Security-Policy" => "default-src 'none'; sandbox",
    "Cross-Origin-Resource-Policy" => "same-origin"
  }.freeze

  # Whether a file is shown as an image on the page (by its declared type;
  # serving checks the bytes too).
  def self.image?(blob)
    INLINE_TYPES.include?(blob.content_type)
  end

  def initialize(blob)
    @blob = blob
  end

  def inline?
    return @inline if defined?(@inline)

    @inline = self.class.image?(@blob) && identified_type == @blob.content_type
  end

  def content_type
    inline? ? @blob.content_type : "application/octet-stream"
  end

  def disposition
    inline? ? "inline" : "attachment"
  end

  private
    def identified_type
      chunk = @blob.service.download_chunk(@blob.key, 0...4.kilobytes)
      Marcel::MimeType.for(StringIO.new(chunk))
    rescue ActiveStorage::FileNotFoundError
      nil
    end
end
