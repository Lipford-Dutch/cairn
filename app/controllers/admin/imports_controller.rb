# Owner-only Basecamp JSON importer UI (/admin/import).
module Admin
  class ImportsController < ApplicationController
    before_action :require_owner

    def new
    end

    def create
      file = params[:file]
      unless file.is_a?(ActionDispatch::Http::UploadedFile)
        @error = "Choose a JSON file to import."
        return render :new, status: :unprocessable_entity
      end

      if file.size > Cairn::Import::Basecamp::MAX_BYTES
        @error = "Import file exceeds the 10 MB limit."
        return render :new, status: :unprocessable_entity
      end

      result = Cairn::Import::Basecamp.import(file.tempfile, owner: Current.member)
      redirect_to project_path(result.project), notice: result.summary, status: :see_other
    rescue Cairn::Import::Basecamp::Error => e
      @error = e.message
      render :new, status: :unprocessable_entity
    end
  end
end
