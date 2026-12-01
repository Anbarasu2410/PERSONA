defmodule Persona.Core.DistributedAdapter do
  @moduledoc """
  BEAM cluster inspection and `:pg` process-group adapter.

  Enables PERSONA to report whether it is running as a single local BEAM node
  or joined to peer BEAM nodes (via `--sname` / `--name`), and exposes process
  group membership for multi-node distributed execution.
  """

  @pg_scope Persona.PG
  @session_group :persona_sessions

  @doc """
  Returns the current BEAM distribution status and connected node names.
  """
  @spec cluster_info() :: %{mode: :standalone | :clustered, self: node(), peers: [node()]}
  def cluster_info do
    peers = Node.list()

    %{
      mode: if(peers == [], do: :standalone, else: :clustered),
      self: Node.self(),
      peers: peers
    }
  end

  @doc """
  Joins a process to the global `:pg` session group under `Persona.PG`.
  """
  @spec join_session_group(pid()) :: :ok
  def join_session_group(pid) when is_pid(pid) do
    :pg.join(@pg_scope, @session_group, pid)
  end

  @doc """
  Lists all active session PIDs visible across connected BEAM nodes.
  """
  @spec cluster_session_pids() :: [pid()]
  def cluster_session_pids do
    :pg.get_members(@pg_scope, @session_group)
  end
end
