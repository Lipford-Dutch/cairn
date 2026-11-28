# Who a to-do is given to. Only active members on its project can be assigned.
# assign_to stages the new set; it is checked on validation and written with
# the to-do, so an invalid set saves nothing.
module Todo::Assigning
  extend ActiveSupport::Concern

  included do
    has_many :assignments, dependent: :destroy
    has_many :assignees, through: :assignments, source: :member

    validate :assignees_must_be_on_project
    after_save :write_assignees
  end

  # The members this to-do can be given to.
  def assignable_members
    project.members.active.by_name
  end

  # Stages the assignees, given as member ids; an empty list clears them.
  def assign_to(member_ids)
    @staged_assignee_ids = Array(member_ids).compact_blank.map(&:to_i).uniq
  end

  private
    def assignees_must_be_on_project
      return if @staged_assignee_ids.nil?

      unknown = @staged_assignee_ids - assignable_members.ids
      errors.add(:assignees, "must be active members of the project") if unknown.any?
    end

    def write_assignees
      return if @staged_assignee_ids.nil?

      ids, @staged_assignee_ids = @staged_assignee_ids, nil
      assignments.where.not(member_id: ids).destroy_all
      (ids - assignments.pluck(:member_id)).each { |member_id| assignments.create!(member_id: member_id) }
      assignments.reset
      assignees.reset
    end
end
