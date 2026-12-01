import Config

config :persona, PersonaWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base:
    "persona_test_secret_key_base_must_be_at_least_64_bytes_long_for_phoenix_cookie_signing",
  server: false

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
