# The bytes of a file in Docs & Files, to a member who can see it. As on the
# web (Upload::Serving), only images say what they are.
class Api::DownloadsController < Api::BaseController
  def show
    file = agent_api.find("project_file", params[:id]).file
    serving = Upload::Serving.new(file.blob)
    response.headers.merge!(Upload::Serving::HEADERS)
    send_file file.blob.service.path_for(file.blob.key), type: serving.content_type,
      disposition: "attachment", filename: file.blob.filename.sanitized
  rescue Errno::ENOENT, ActiveStorage::FileNotFoundError, ActionController::MissingFile
    render_error "Not found.", :not_found
  end
end
