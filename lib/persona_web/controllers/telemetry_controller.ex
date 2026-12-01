defmodule PersonaWeb.TelemetryController do
  @moduledoc """
  HTTP export endpoint delivering session telemetry logs in JSONL format for
  Computing Education Research evaluation.
  """

  use PersonaWeb, :controller

  alias Persona.Storage.TelemetryExporter

  @doc """
  Streams the JSONL telemetry log for `session_id` as a downloadable file.
  """
  @spec export(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def export(conn, %{"session_id" => session_id}) do
    safe_id = String.replace(session_id, ~r/[^a-zA-Z0-9_-]/, "")
    jsonl = TelemetryExporter.export_session_jsonl(session_id)

    conn
    |> put_resp_content_type("application/x-ndjson")
    |> put_resp_header("content-disposition", ~s(attachment; filename="#{safe_id}-telemetry.jsonl"))
    |> send_resp(200, jsonl)
  end
end
