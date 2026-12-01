import Config

config :persona, PersonaWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base:
    "persona_test_secret_key_base_must_be_at_least_64_bytes_long_for_phoenix_cookie_signing",
  server: false

config :persona,
  profile_store_file: "tmp/test_data/profiles_test.dets",
  telemetry_log_file: "tmp/test_data/events_test.jsonl"

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
