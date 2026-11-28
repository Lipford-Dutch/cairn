# The archived projects you can see, kept out of the main list.
class ArchivedProjectsController < ApplicationController
  def index
    @projects = access.projects.archived.by_name
  end
end
