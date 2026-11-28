# Removes files that are on no item and have waited more than a day (see
# Upload.abandoned): uploads never saved into anything, and the files of a
# deleted item or comment if their own purge did not run. Scheduled in
# config/recurring.yml.
class PurgeUnattachedFilesJob < ApplicationJob
  queue_as :default

  def perform
    Upload.abandoned.find_each(&:purge)
  end
end
