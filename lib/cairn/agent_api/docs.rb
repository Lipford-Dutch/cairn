module Cairn
  class AgentApi
    # Docs & Files: folders, links and files (notes are in Writings).
    module Docs
      def create_folder(project_id:, name:, parent_id: nil)
        project = team_project(project_id)
        folder = Folder.make(project: project, by: agent, name: Input.text("name", name, required: true), parent: folder_of(project, parent_id))
        invalid!(folder) unless folder.persisted?
        Shapes.folder(folder)
      end

      def update_folder(folder_id:, **changes)
        folder = find("folder", folder_id)
        if changes.key?(:name)
          folder.rename(by: agent, name: Input.text("name", changes[:name], required: true)) || invalid!(folder)
        end
        if changes.key?(:parent_id)
          folder.move_to!(folder_of(folder.project, changes[:parent_id]), by: agent) || invalid!(folder)
        end
        Shapes.folder(folder.reload)
      end

      # Only an empty folder is deleted.
      def delete_folder(folder_id:)
        folder = find("folder", folder_id)
        folder.remove(by: agent) || invalid!(folder)
        deleted(folder)
      end

      def add_link(project_id:, url:, title: nil, description: nil, folder_id: nil)
        project = find("project", project_id)
        link = ProjectLink.add(project: project, by: agent, url: Input.text("url", url, required: true), title: Input.text("title", title),
          description: Input.text("description", description), folder: folder_of(project, folder_id))
        invalid!(link) unless link.persisted?
        Shapes.project_link(link)
      end

      def update_link(link_id:, **changes)
        link = find("project_link", link_id)
        details = vault_details(changes)
        details[:url] = Input.text("url", changes[:url], required: true) if changes.key?(:url)
        link.revise(by: agent, **details) || invalid!(link) if details.any?
        link.move_to_folder!(folder_of(link.project, changes[:folder_id]), by: agent) if changes.key?(:folder_id)
        Shapes.project_link(link.reload)
      end

      # files are uploads, as a multipart request carries them.
      def upload_files(project_id:, files:, folder_id: nil)
        project = find("project", project_id)
        files = Array.wrap(files)
        unless files.any? && files.all?(ActionDispatch::Http::UploadedFile)
          raise Invalid, "files must be sent as multipart/form-data"
        end

        uploaded = ProjectFile.upload(project: project, by: agent, files: files, folder: folder_of(project, folder_id))
        { data: uploaded.map { |file| Shapes.project_file(file) } }
      rescue Upload::Refused => error
        raise Invalid, error.message
      end

      def update_file(file_id:, **changes)
        file = find("project_file", file_id)
        details = vault_details(changes)
        file.revise(by: agent, **details) || invalid!(file) if details.any?
        file.move_to_folder!(folder_of(file.project, changes[:folder_id]), by: agent) if changes.key?(:folder_id)
        Shapes.project_file(file.reload)
      end

      private
        def vault_details(changes)
          details = {}
          details[:title] = Input.text("title", changes[:title], required: true) if changes.key?(:title)
          details[:description] = Input.text("description", changes[:description]) if changes.key?(:description)
          details
        end
    end
  end
end
