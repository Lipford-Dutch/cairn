# A project's People tab, and adding and removing members on it.
class Projects::MembershipsController < ApplicationController
  include ProjectScoped

  def index
    @memberships = @project.memberships.includes(member: :owned_by).joins(:member).merge(Member.by_name)
  end

  def create
    member = Member.active.find(params.expect(membership: [ :member_id ])[:member_id])
    @project.add_member!(member, by: Current.member)
    redirect_to project_people_path(@project), notice: "#{member.name} is on the project.", status: :see_other
  end

  def destroy
    membership = @project.memberships.find(params[:id])
    @project.remove_member!(membership.member, by: Current.member)
    redirect_to after_removal_path, notice: "#{membership.member.name} is off the project.", status: :see_other
  end

  private
    # Removing yourself can take the project out of your sight.
    def after_removal_path
      Access.new(Current.member).see?(@project) ? project_people_path(@project) : projects_path
    end
end
