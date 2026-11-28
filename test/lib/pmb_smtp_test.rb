require "test_helper"

# Email settings come from the environment (M10); with no host, email is off.
class PmbSmtpTest < ActiveSupport::TestCase
  test "no host means email is off" do
    with_env("PMB_SMTP_HOST" => nil) { assert_not Pmb::Smtp.configured? }
    with_env("PMB_SMTP_HOST" => " ") { assert_not Pmb::Smtp.configured? }
  end

  test "settings are read from the environment" do
    env = { "PMB_SMTP_HOST" => "smtp.example.org", "PMB_SMTP_PORT" => nil, "PMB_SMTP_USERNAME" => "pmb",
      "PMB_SMTP_PASSWORD" => "secret", "PMB_SMTP_TLS" => nil, "PMB_SMTP_FROM" => nil }
    with_env(env) do
      assert Pmb::Smtp.configured?
      assert_equal({ address: "smtp.example.org", port: 587, user_name: "pmb", password: "secret", authentication: :plain,
        enable_starttls_auto: true, tls: false, open_timeout: 10, read_timeout: 10 }, Pmb::Smtp.settings)
      assert_equal "pmb@example.org", Pmb::Smtp.from
    end
    with_env(env.merge("PMB_SMTP_TLS" => "tls", "PMB_SMTP_USERNAME" => nil)) do
      assert_equal [ 465, true, false, nil ], Pmb::Smtp.settings.values_at(:port, :tls, :enable_starttls_auto, :authentication)
    end
    with_env(env.merge("PMB_SMTP_TLS" => "sometimes")) do
      assert_raises(ArgumentError) { Pmb::Smtp.settings }
    end
  end
end
