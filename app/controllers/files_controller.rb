# Sends a stored file to a member who can see an item it is on (or to its
# uploader, before it is on one). Anyone else, or a signed id that is not
# real, gets not found. Only images are shown in the browser; everything else
# is a download (see Upload::Serving).
class FilesController < ApplicationController
  allow_unauthenticated_access only: :show
  before_action :require_authentication, only: :show, unless: -> { params[:share_token].present? }

  def show
    blob = ActiveStorage::Blob.find_signed(params[:signed_id])
    raise ActiveRecord::RecordNotFound unless blob && allowed_file?(blob)

    serving = Upload::Serving.new(blob)
    response.headers.merge!(Upload::Serving::HEADERS)
    if params[:share_token].present?
      response.headers["Cache-Control"] = "private, no-store"
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
    end
    send_file blob.service.path_for(blob.key), type: serving.content_type,
      disposition: serving.disposition, filename: blob.filename.sanitized
  rescue Errno::ENOENT, ActiveStorage::FileNotFoundError
    head :not_found
  end

  private
    def allowed_file?(blob)
      return true if resume_session && access.see_file?(blob)
      return false if params[:share_token].blank?

      link = ShareLink.find_by_token(params[:share_token])
      link.present? && shown_by?(link.shareable, blob)
    end

    # A share link serves only the files its item's text shows now: not one
    # an earlier version of a note still holds (NoteRevision), nor one in a
    # comment, which the public page never shows.
    def shown_by?(item, blob)
      ActionText::RichText.where(record: item).any? do |text|
        text.body&.attachables&.any? { |attachable| attachable.is_a?(ActiveStorage::Blob) && attachable.id == blob.id }
      end
    end
end
