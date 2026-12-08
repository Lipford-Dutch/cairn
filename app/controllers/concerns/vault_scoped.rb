# What the Docs & Files controllers (v0.3) share: the vault for a folder with
# the page's type and sort, and where a folder (or the top) lives.
module VaultScoped
  extend ActiveSupport::Concern

  private
    def build_vault(folder)
      Vault.new(@project, Current.member, folder: folder, type: params[:type].presence, sort: params[:sort].presence)
    end

    def vault_location(folder)
      folder ? project_folder_path(@project, folder) : project_vault_path(@project)
    end

    # A folder of this project named by a parameter, or nil for the top.
    def folder_from(param)
      value = params[param]
      value.present? ? @project.folders.find(value) : nil
    end
end
