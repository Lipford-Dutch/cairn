module Cairn
  class AgentApi
    # Starting, changing, archiving and staffing projects. An agent does this
    # only when its owner let it start projects (Access#create_project?);
    # people as on the web.
    module Projects
      def create_project(name:, description: nil)
        name = Input.text("name", name, required: true)
        project = Project.start(by: agent, name: name, description: Input.text("description", description))
        invalid!(project) unless project.persisted?
        Shapes.project(project)
      end

      def update_project(project_id:, **changes)
        project = managed_project(project_id)
        details = {}
        details[:name] = Input.text("name", changes[:name], required: true) if changes.key?(:name)
        details[:description] = Input.text("description", changes[:description]) if changes.key?(:description)
        project.revise(by: agent, **details) || invalid!(project)
        Shapes.project(project)
      end

      def archive_project(project_id:)
        project = managed_project(project_id)
        project.archive!(by: agent)
        Shapes.project(project)
      end

      def restore_project(project_id:)
        project = managed_project(project_id)
        project.restore!(by: agent)
        Shapes.project(project)
      end

      def add_member(project_id:, member_id:, role: nil)
        project = managed_project(project_id)
        role = Input.choice("role", role, Membership::ROLES) || "member"
        access.change!(project)
        # Anyone who may be added (Project#addable_members) or is on it already.
        id = Input.id("member_id", member_id, required: true)
        member = project.addable_members(by: agent).find { |candidate| candidate.id == id } || project.members.active.find(id)
        membership = project.add_member!(member, by: agent, role: role)
        Shapes.member(member).merge(role: membership.role)
      end

      def change_member(project_id:, member_id:, role:)
        project = managed_project(project_id)
        role = Input.choice("role", role, Membership::ROLES) or raise Invalid, "role is required"
        access.change!(project)
        membership = project.memberships.find_by!(member_id: Input.id("member_id", member_id, required: true))
        project.change_role!(membership, role: role, by: agent)
        Shapes.member(membership.member).merge(role: membership.role)
      end

      def remove_member(project_id:, member_id:)
        project = managed_project(project_id)
        access.change!(project)
        member = project.members.find(Input.id("member_id", member_id, required: true))
        project.remove_member!(member, by: agent)
        { id: member.id, removed: true }
      end

      private
        def managed_project(id)
          project = team_project(id)
          unless agent.person? || access.create_project?
            raise NotAllowed, "this agent may not manage projects; its owner can allow it on their profile"
          end

          project
        end
    end
  end
end
