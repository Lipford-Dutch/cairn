require "test_helper"

class PurgeUnattachedFilesJobTest < ActiveJob::TestCase
  setup do
    @pat = members(:person)
  end

  def path(blob)
    blob.service.path_for(blob.key)
  end

  test "purges files on no item after a day, and never an attached or fresh one" do
    abandoned = upload_file("notes.txt", by: @pat)
    fresh = upload_file("notes.txt", by: @pat)
    attached = upload_file("photo.png", by: @pat)
    assert messages(:kickoff).comment(by: @pat, body: embed(attached)).persisted?
    abandoned.update_column(:created_at, 25.hours.ago)
    attached.update_column(:created_at, 3.days.ago)

    PurgeUnattachedFilesJob.perform_now

    assert_not ActiveStorage::Blob.exists?(abandoned.id)
    assert_not File.exist?(path(abandoned))
    assert ActiveStorage::Blob.exists?(fresh.id)
    assert File.exist?(path(fresh))
    assert ActiveStorage::Blob.exists?(attached.id)
    assert File.exist?(path(attached))
  end

  test "a deleted comment's files fall to the same rule, and meanwhile no one fetches them" do
    blob = upload_file("notes.txt", by: @pat)
    comment = messages(:kickoff).comment(by: @pat, body: embed(blob))
    blob.update_column(:created_at, 2.days.ago)
    comment.remove(by: @pat) # its own purge is queued, not run, here

    assert_not Access.new(@pat).see_file?(blob.reload)
    PurgeUnattachedFilesJob.perform_now
    assert_not ActiveStorage::Blob.exists?(blob.id)
    assert_not File.exist?(path(blob))
  end

  test "is scheduled in production" do
    schedule = YAML.load(ERB.new(Rails.root.join("config/recurring.yml").read).result)
    assert_equal "PurgeUnattachedFilesJob", schedule.dig("production", "purge_unattached_files", "class")
  end
end
