# Everything given to you, across your projects.
class AssignmentsController < ApplicationController
  def index
    @groups = Assignments.new(Current.member).groups
  end
end
