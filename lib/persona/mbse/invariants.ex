defmodule Persona.MBSE.Invariants do
  @moduledoc """
  Fixed systems-engineering learning invariants shared across all PERSONA
  Software Product Line (SPL) game themes.

  Every themed scenario—whether Visual Gallery Synchronization or Rural Outage
  Routing—must preserve and verify these identical distributed-systems invariants.
  """

  @type t ::
          :message_passing
          | :fault_tolerance
          | :network_partition
          | :state_reconciliation

  @all_invariants [
    :message_passing,
    :fault_tolerance,
    :network_partition,
    :state_reconciliation
  ]

  @descriptions %{
    message_passing: %{
      title: "Causal Message Passing",
      summary:
        "State updates propagate across connected nodes carrying monotonic Lamport timestamps.",
      success_criteria: "All reachable nodes record the published update with updated clocks."
    },
    fault_tolerance: %{
      title: "Process Fault Tolerance & Supervision",
      summary:
        "When an isolated node process crashes, its OTP supervisor restarts it without halting healthy peers.",
      success_criteria:
        "The crashed node restarts under supervision with a new process ID while the cluster stays available."
    },
    network_partition: %{
      title: "Network Partition Awareness",
      summary:
        "When links break between nodes, isolated partitions continue local operations while diverging safely.",
      success_criteria:
        "Updates made during a partition are isolated to reachable peers until links are restored."
    },
    state_reconciliation: %{
      title: "Convergent State Reconciliation",
      summary:
        "After a partition heals or a node recovers, peers exchange versioned state to reach agreement.",
      success_criteria:
        "All healthy nodes hold identical latest-version state values after anti-entropy sync."
    }
  }

  @doc """
  Returns the canonical list of supported distributed-systems invariants.
  """
  @spec all() :: [t()]
  def all, do: @all_invariants

  @doc """
  Returns true if the given atom is a recognized learning invariant.
  """
  @spec valid?(term()) :: boolean()
  def valid?(invariant), do: invariant in @all_invariants

  @doc """
  Returns educational metadata for a given invariant.
  """
  @spec describe(t()) :: map()
  def describe(invariant) when invariant in @all_invariants do
    Map.fetch!(@descriptions, invariant)
  end

  @doc """
  Verifies whether all healthy nodes in a cluster snapshot have converged to
  identical key-value state maps.
  """
  @spec state_converged?(%{optional(String.t()) => map()}) :: boolean()
  def state_converged?(healthy_node_states) when map_size(healthy_node_states) <= 1, do: true

  def state_converged?(healthy_node_states) when is_map(healthy_node_states) do
    healthy_node_states
    |> Map.values()
    |> Enum.uniq()
    |> length() == 1
  end

  @doc """
  Verifies that at least one healthy node remains available to serve learners.
  """
  @spec cluster_available?(non_neg_integer()) :: boolean()
  def cluster_available?(healthy_count) when is_integer(healthy_count) do
    healthy_count >= 1
  end
end
