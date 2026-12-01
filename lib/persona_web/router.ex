defmodule PersonaWeb.Router do
  @moduledoc """
  HTTP and LiveView routing for PERSONA.
  """

  use PersonaWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :ensure_persona_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {PersonaWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", PersonaWeb do
    pipe_through :browser

    live "/", GameLive, :index
    live "/play/:session_id", GameLive, :show
    get "/export/telemetry/:session_id", TelemetryController, :export
  end

  defp ensure_persona_session(conn, _opts) do
    case get_session(conn, :persona_session_id) do
      nil ->
        id = "s-#{System.unique_integer([:positive])}"
        put_session(conn, :persona_session_id, id)

      _existing ->
        conn
    end
  end
end
