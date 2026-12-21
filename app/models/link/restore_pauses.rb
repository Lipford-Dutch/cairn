# What a restore paused so a restored copy never posts as the live install
# (Cairn::Restore, SPEC §6.3): Link v1 connections paused with reason
# restore, and outbound webhooks marked paused_by_restore_at. On the live
# install the owner resumes them all at once from /admin.
module Link::RestorePauses
  module_function

  def connections
    Link::Connection.where(status: "paused", status_reason: "restore").order(:id)
  end

  def webhooks
    Webhook.paused_by_restore.includes(:project).order(:id)
  end

  def any?
    connections.exists? || webhooks.exists?
  end

  # Resumes every webhook, then every connection, which each asks its app
  # first. Returns the sentences for the ones that could not be resumed.
  def resume_all!(by:)
    raise NotAllowed, "only the owner of Cairn resumes what a restore paused" unless by&.owner? && by.active?

    webhooks.each { |webhook| webhook.update!(active: true) }
    connections.filter_map { |connection| connection.resume!(by: by) }
  end
end
