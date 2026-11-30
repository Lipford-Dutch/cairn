require "test_helper"

# Email settings come from the environment (M10); with no host, email is off.
class CairnSmtpTest < ActiveSupport::TestCase
  test "no host means email is off" do
    with_env("CAIRN_SMTP_HOST" => nil) { assert_not Cairn::Smtp.configured? }
    with_env("CAIRN_SMTP_HOST" => " ") { assert_not Cairn::Smtp.configured? }
  end

  test "settings are read from the environment" do
    env = { "CAIRN_SMTP_HOST" => "smtp.example.org", "CAIRN_SMTP_PORT" => nil, "CAIRN_SMTP_USERNAME" => "cairn",
      "CAIRN_SMTP_PASSWORD" => "secret", "CAIRN_SMTP_TLS" => nil, "CAIRN_SMTP_FROM" => nil }
    with_env(env) do
      assert Cairn::Smtp.configured?
      assert_equal({ address: "smtp.example.org", port: 587, user_name: "cairn", password: "secret", authentication: :plain,
        enable_starttls_auto: true, tls: false, open_timeout: 10, read_timeout: 10 }, Cairn::Smtp.settings)
      assert_equal "cairn@example.org", Cairn::Smtp.from
    end
    with_env(env.merge("CAIRN_SMTP_TLS" => "tls", "CAIRN_SMTP_USERNAME" => nil)) do
      assert_equal [ 465, true, false, nil ], Cairn::Smtp.settings.values_at(:port, :tls, :enable_starttls_auto, :authentication)
    end
    with_env(env.merge("CAIRN_SMTP_TLS" => "sometimes")) do
      assert_raises(ArgumentError) { Cairn::Smtp.settings }
    end
  end
end
