# Docs & Files (v0.3) for tests: a file from test/fixtures/files as an
# upload, and a file uploaded straight to a project.
module VaultTestHelper
  def vault_upload(name, content_type: nil)
    Rack::Test::UploadedFile.new(file_fixture(name), content_type || Marcel::MimeType.for(name: name))
  end

  def upload_to_project(project, name, by:, folder: nil, content_type: nil)
    ProjectFile.upload(project: project, by: by, files: [ vault_upload(name, content_type: content_type) ], folder: folder).first
  end
end
