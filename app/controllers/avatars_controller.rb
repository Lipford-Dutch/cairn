# Sends a member's profile picture to anyone signed in, from local disk, never
# by a redirect to a storage URL. The bytes must agree with the declared image
# type (Upload::Serving) or the picture is not found, so nothing but a plain
# raster image is ever shown inline. The URL carries the blob's id
# (members_helper), so a new picture is a new URL and the old one may be
# cached privately for a long time.
class AvatarsController < ApplicationController
  def show
    member = Member.find(params[:member_id])
    raise ActiveRecord::RecordNotFound unless member.avatar?

    blob = member.avatar.blob
    serving = Upload::Serving.new(blob)
    raise ActiveRecord::RecordNotFound unless serving.inline?

    response.headers.merge!(Upload::Serving::HEADERS)
    if params[:v] == blob.id.to_s
      expires_in 1.year, public: false
    else
      expires_now
    end
    return unless stale?(etag: blob.checksum, public: false)

    send_file blob.service.path_for(blob.key), type: blob.content_type, disposition: "inline",
      filename: "avatar#{File.extname(blob.filename.to_s).downcase}"
  rescue Errno::ENOENT, ActiveStorage::FileNotFoundError
    head :not_found
  end
end
