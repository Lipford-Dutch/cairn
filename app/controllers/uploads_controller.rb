# Starts an upload from the formatted-text editor: Active Storage's direct
# upload, but signed in, size-checked and marked with who uploaded it (see
# Upload.start). Any metadata the browser sends is ignored.
class UploadsController < ActiveStorage::DirectUploadsController
  include Authentication

  rescue_from(NotAllowed) { |error| render json: { error: error.message }, status: :forbidden }
  rescue_from(Upload::Refused) { |error| render json: { error: error.message }, status: :unprocessable_content }

  def create
    blob = Upload.start(by: Current.member, **blob_args.slice(:filename, :byte_size, :checksum, :content_type))
    render json: direct_upload_json(blob)
  end
end
