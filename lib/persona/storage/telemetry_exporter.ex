defmodule Persona.Storage.TelemetryExporter do
  @moduledoc """
  Telemetry collector and JSONL exporter for Computing Education Research.

  Subscribes to all `[:persona, ...]` telemetry events, keeps a bounded
  in-memory ring buffer per session, and appends structured JSONL records to
  disk for reproducible classroom evaluation.
  """

  use GenServer

  @handler_id "persona-telemetry-exporter"
  @max_buffer 500

  @events [
    [:persona, :node, :replicated],
    [:persona, :node, :crashed],
    [:persona, :node, :recovered],
    [:persona, :cluster, :partitioned],
    [:persona, :cluster, :healed],
    [:persona, :cluster, :reconciled],
    [:persona, :session, :quest_completed]
  ]

  @doc """
  Starts the `TelemetryExporter` process.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Returns recent recorded telemetry events, optionally filtered by `session_id`.
  """
  @spec recent_events(String.t() | nil) :: [map()]
  def recent_events(session_id \\ nil) do
    GenServer.call(__MODULE__, {:recent_events, session_id})
  end

  @doc """
  Serializes recorded events for `session_id` into newline-delimited JSON (JSONL).
  """
  @spec export_session_jsonl(String.t()) :: String.t()
  def export_session_jsonl(session_id) do
    session_id
    |> recent_events()
    |> Enum.reverse()
    |> Enum.map_join("\n", &Jason.encode!/1)
  end

  @doc false
  def handle_telemetry_event(event, measurements, metadata, server_pid) do
    record = %{
      timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
      event: Enum.map_join(event, ".", &Atom.to_string/1),
      measurements: sanitize_map(measurements),
      metadata: sanitize_map(metadata)
    }

    GenServer.cast(server_pid, {:record, record})
  end

  @impl true
  def init(opts) do
    log_path =
      Keyword.get_lazy(opts, :log_path, fn ->
        Application.get_env(:persona, :telemetry_log_file, "priv/telemetry/events.jsonl")
      end)

    log_path |> Path.dirname() |> File.mkdir_p!()

    :telemetry.detach(@handler_id)
    :ok = :telemetry.attach_many(@handler_id, @events, &__MODULE__.handle_telemetry_event/4, self())

    {:ok, %{log_path: log_path, buffer: []}}
  end

  @impl true
  def handle_cast({:record, record}, state) do
    line = Jason.encode!(record) <> "\n"
    File.write!(state.log_path, line, [:append])
    new_buffer = Enum.take([record | state.buffer], @max_buffer)
    {:noreply, %{state | buffer: new_buffer}}
  end

  @impl true
  def handle_call({:recent_events, nil}, _from, state) do
    {:reply, state.buffer, state}
  end

  @impl true
  def handle_call({:recent_events, session_id}, _from, state) do
    filtered =
      Enum.filter(state.buffer, fn rec ->
        Map.get(rec.metadata, "session_id") == session_id or
          Map.get(rec.metadata, :session_id) == session_id
      end)

    {:reply, filtered, state}
  end

  @impl true
  def terminate(_reason, _state) do
    :telemetry.detach(@handler_id)
    :ok
  end

  defp sanitize_map(map) when is_map(map) do
    Map.new(map, fn {k, v} ->
      key = to_string(k)

      val =
        cond do
          is_binary(v) or is_number(v) or is_boolean(v) or is_nil(v) -> v
          is_atom(v) -> Atom.to_string(v)
          true -> inspect(v)
        end

      {key, val}
    end)
  end
end
