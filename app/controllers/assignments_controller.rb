# Everything given to you (or a teammate in shared projects), across your
# projects, grouped by project or by due date.
class AssignmentsController < ApplicationController
  def index
    @group_by = params[:group] == "due" ? "due" : "project"
    @teammates = Assignments.teammates_for(Current.member)
    @assignee = selected_assignee
    @assignments = Assignments.new(@assignee, viewer: Current.member)
    if @group_by == "due"
      @due_groups = @assignments.due_groups
    else
      @groups = @assignments.groups
    end
  end

  private
    def selected_assignee
      member_id = params[:member_id].to_s
      return Current.member unless member_id.match?(/\A\d+\z/)

      @teammates.find { |member| member.id == member_id.to_i } || Current.member
    end
end
