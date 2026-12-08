# Nightly job (config/recurring.yml) that permanently deletes soft-deleted
# items older than 30 days (Trashable::RETENTION).
class PurgeTrashJob < ApplicationJob
  queue_as :default

  def perform
    purged = 0
    TrashBin::MODELS.each do |model|
      model.expired_trash.find_each do |record|
        record.destroy!
        purged += 1
      end
    end
    purged
  end
end
