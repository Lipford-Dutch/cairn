# Sends a stored file to a member who can see an item it is on (or to its
# uploader, before it is on one). Anyone else, or a signed id that is not
# real, gets not found. Only images are shown in the browser; everything else
# is a download (see Upload::Serving).
class FilesController < ApplicationController
  def show
    blob = ActiveStorage::Blob.find_signed(params[:signed_id])
    raise ActiveRecord::RecordNotFound unless blob && access.see_file?(blob)

    serving = Upload::Serving.new(blob)
    response.headers.merge!(Upload::Serving::HEADERS)
    send_file blob.service.path_for(blob.key), type: serving.content_type,
      disposition: serving.disposition, filename: blob.filename.sanitized
  rescue Errno::ENOENT, ActiveStorage::FileNotFoundError
    head :not_found
  end
end
