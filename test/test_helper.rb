ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/install_test_helper"
require_relative "test_helpers/upload_test_helper"
require_relative "test_helpers/agent_test_helper"
require_relative "test_helpers/work_test_helper"
require_relative "test_helpers/notification_test_helper"
require_relative "test_helpers/vault_test_helper"
require_relative "test_helpers/link_test_helper"

module ActiveSupport
  class TestCase
    include InstallTestHelper, UploadTestHelper, AgentTestHelper, WorkTestHelper, NotificationTestHelper, VaultTestHelper, LinkTestHelper
    # Jobs are queued, never run behind a test's back; perform_enqueued_jobs runs them.
    include ActiveJob::TestHelper

    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # The cache holds the sign-in rate limit counts; start each test with none.
    setup { Rails.cache.clear }
  end
end
