# A project's People tab, and adding and removing members on it.
class Projects::MembershipsController < ApplicationController
  include ProjectScoped

  rescue_from Project::Roster::ClientElsewhere, with: :refused

  def index
    @memberships = @project.memberships.includes(member: :owned_by).joins(:member).merge(Member.by_name)
  end

  def create
    attributes = params.expect(membership: [ :member_id, :role ])
    access.change!(@project)
    # Only someone the add list offers (Project#addable_members) or already
    # on the project: a hand-made id finds no one else, and names no one.
    id = attributes[:member_id].to_i
    member = @project.addable_members(by: Current.member).find { |candidate| candidate.id == id } || @project.members.active.find(id)
    role = Membership::ROLES.include?(attributes[:role]) ? attributes[:role] : "member"
    @project.add_member!(member, by: Current.member, role: role)
    notice = role == "client" ? "#{member.name} is on the project as a client." : "#{member.name} is on the project."
    redirect_to project_people_path(@project), notice: notice, status: :see_other
  end

  # Makes someone a client, or a team member again (v0.4).
  def update
    membership = @project.memberships.find(params[:id])
    role = params.expect(membership: [ :role ])[:role]
    raise ActionController::BadRequest, "unknown role" unless Membership::ROLES.include?(role)

    @project.change_role!(membership, role: role, by: Current.member)
    notice = membership.client? ? "#{membership.member.name} is now a client." : "#{membership.member.name} is now on the team."
    redirect_to project_people_path(@project), notice: notice, status: :see_other
  end

  def destroy
    membership = @project.memberships.find(params[:id])
    @project.remove_member!(membership.member, by: Current.member)
    redirect_to after_removal_path, notice: "#{membership.member.name} is off the project.", status: :see_other
  end

  private
    # Said on the People tab, rather than a bare refusal: the add form can
    # ask for a role the person may not be given.
    def refused(error)
      redirect_to project_people_path(@project), alert: "#{error.message.upcase_first}.", status: :see_other
    end

    # Removing yourself can take the project out of your sight.
    def after_removal_path
      Access.new(Current.member).see?(@project) ? project_people_path(@project) : projects_path
    end
end
