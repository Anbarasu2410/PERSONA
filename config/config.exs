import Config

config :persona,
  generators: [timestamp_type: :utc_datetime]

config :persona, PersonaWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: PersonaWeb.ErrorHTML, json: PersonaWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Persona.PubSub,
  live_view: [signing_salt: "persona_lv_salt_01"]

config :esbuild,
  version: "0.21.5",
  persona: [
    args: ~w(js/app.js css/app.css --bundle --target=es2017 --outdir=../priv/static/assets),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :session_id, :node_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
