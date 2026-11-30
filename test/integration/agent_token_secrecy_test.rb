require "test_helper"

# An agent's token is never written down in plain form: not in the log, not
# in the database. scripts/accept.sh checks the same on a live install.
class AgentTokenSecrecyTest < ActionDispatch::IntegrationTest
  setup do
    @log = StringIO.new
    @logger = ActiveSupport::Logger.new(@log)
    Rails.logger.broadcast_to(@logger)
  end

  teardown { Rails.logger.stop_broadcasting_to(@logger) }

  test "the token is not in the log, whether sent as a header or a parameter" do
    token = agent_token_on(projects(:alpha))

    get "/api/projects", headers: bearer(token)
    assert_response :ok
    post "/api/cards/#{cards(:frame_walls).id}/comments", headers: bearer(token), params: { body: "Logged?", token: token }, as: :json
    assert_response :created
    get "/api/projects?token=#{token}&access_token=#{token}"
    post "/mcp", headers: bearer(token), params: { jsonrpc: "2.0", id: 1, method: "tools/list" }, as: :json
    get "/api/projects", headers: { "Authorization" => "Bearer #{token}x" }

    assert_match "/api/projects", @log.string, "the log was captured"
    assert_not_includes @log.string, token
    assert_not_includes @log.string, token.delete_prefix(AgentToken::PREFIX)
  end

  test "Authorization is filtered wherever request headers are shown" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("HTTP_AUTHORIZATION" => "Bearer cairn_secret", "token" => "cairn_secret")
    assert_equal "[FILTERED]", filtered["HTTP_AUTHORIZATION"]
    assert_equal "[FILTERED]", filtered["token"]
  end

  test "the token is not stored anywhere in the database, and is not in the log when made on the web" do
    sign_in_as members(:person)
    post agents_path, params: { agent: { name: "Web bot" } }
    assert_response :created
    token = response.parsed_body.at_css("#agent-token").text.strip
    assert_match(/\Acairn_/, token)
    assert_equal "no-store", response.headers["Cache-Control"]

    assert_not_includes @log.string, token
    connection = ActiveRecord::Base.connection
    connection.tables.each do |table|
      connection.select_rows("SELECT * FROM #{connection.quote_table_name(table)}").flatten.each do |value|
        assert_not value.to_s.include?(token.delete_prefix(AgentToken::PREFIX)), "the token is in #{table}"
      end
    end
    assert AgentToken.authenticate(token)
  end
end
