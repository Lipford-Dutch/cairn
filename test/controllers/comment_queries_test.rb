require "test_helper"

# An item with many comments, each with a mention and a file, loads in the
# same number of queries as one with a single comment.
class CommentQueriesTest < ActionDispatch::IntegrationTest
  setup do
    @message = messages(:kickoff)
    @pat = members(:person)
    @sam = members(:teammate)
    sign_in_as @pat
  end

  def add_comments(count)
    count.times do |i|
      blob = upload_file(i.even? ? "photo.png" : "notes.txt", by: @pat)
      assert @message.comment(by: i.even? ? @pat : @sam, body: "<p>Number #{i} for #{mention(i.even? ? @sam : @pat)}</p>#{embed(blob)}").persisted?
    end
  end

  def queries_to_load
    count = 0
    counter = lambda do |*, payload|
      next if payload[:cached] || payload[:name].in?(%w[ SCHEMA TRANSACTION ])

      count += 1
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      get project_message_path(projects(:alpha), @message)
    end
    assert_response :success
    count
  end

  test "200 comments take no more queries than one" do
    add_comments(1)
    one = queries_to_load
    add_comments(199)
    many = queries_to_load
    assert_select ".comment", 200
    assert_select ".comment .mention", 200
    assert_select ".comment img", 101 # every even-numbered comment of each batch has a photo
    assert_operator many, :<=, one, "one comment took #{one} queries, 200 took #{many}"
  end
end
