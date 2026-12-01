defmodule Persona.MBSE.SILoop do
  @moduledoc """
  Bounded Super Intelligence (SI) Generate-Verify-Refine pipeline constrained
  by MBSE/SPL validation gates.

  Each iteration generates a candidate `ScenarioSpec`, validates structural,
  topological, accessibility, and quest-reachability invariants deterministically,
  and feeds any diagnostics back into the next iteration up to `max_iterations`.
  """

  alias Persona.MBSE.{
    DeterministicGenerator,
    Invariants,
    LearnerProfile,
    ScenarioSpec
  }

  @default_max_iterations 3

  @type loop_report :: %{
          attempts: pos_integer(),
          history: [%{attempt: pos_integer(), status: :ok | :error, errors: [String.t()]}]
        }

  @doc """
  Runs the bounded generate-verify-refine loop for a `LearnerProfile`.

  Options:
  - `:invariants` - list of target invariants (defaults to `Invariants.all/0`)
  - `:generator` - module implementing `Persona.MBSE.ScenarioGenerator`
  - `:max_iterations` - positive integer bound (defaults to `#{@default_max_iterations}`)
  """
  @spec run(LearnerProfile.t(), keyword()) ::
          {:ok, ScenarioSpec.t(), loop_report()}
          | {:error, :max_iterations_exceeded | {:generator_failed, term()}, map()}
  def run(%LearnerProfile{} = profile, opts \\ []) do
    invariants = Keyword.get(opts, :invariants, Invariants.all())
    generator = Keyword.get(opts, :generator, DeterministicGenerator)
    max_iterations = Keyword.get(opts, :max_iterations, @default_max_iterations)

    do_loop(profile, invariants, generator, max_iterations, 1, [], [])
  end

  defp do_loop(_profile, _invariants, _generator, max_iterations, attempt, last_errors, history)
       when attempt > max_iterations do
    {:error, :max_iterations_exceeded,
     %{
       attempts: max_iterations,
       last_errors: last_errors,
       history: Enum.reverse(history)
     }}
  end

  defp do_loop(profile, invariants, generator, max_iterations, attempt, feedback, history) do
    case generator.generate(profile, invariants, feedback, attempt) do
      {:ok, %ScenarioSpec{} = spec} ->
        case verify_candidate(spec, invariants) do
          :ok ->
            entry = %{attempt: attempt, status: :ok, errors: []}

            {:ok, spec,
             %{
               attempts: attempt,
               history: Enum.reverse([entry | history])
             }}

          {:error, errors} ->
            entry = %{attempt: attempt, status: :error, errors: errors}

            do_loop(
              profile,
              invariants,
              generator,
              max_iterations,
              attempt + 1,
              errors,
              [entry | history]
            )
        end

      {:error, reason} ->
        {:error, {:generator_failed, reason},
         %{attempts: attempt, history: Enum.reverse(history)}}
    end
  end

  @doc """
  Deterministic verification gate combining `ScenarioSpec.validate/1` with
  invariant-coverage and primary-node checks.
  """
  @spec verify_candidate(ScenarioSpec.t(), [Invariants.t()]) :: :ok | {:error, [String.t()]}
  def verify_candidate(%ScenarioSpec{} = spec, expected_invariants) do
    base_errors =
      case ScenarioSpec.validate(spec) do
        :ok -> []
        {:error, errs} -> errs
      end

    coverage_errors = verify_invariant_coverage(spec, expected_invariants)
    primary_errors = verify_primary_present(spec)

    case base_errors ++ coverage_errors ++ primary_errors do
      [] -> :ok
      all_errors -> {:error, all_errors}
    end
  end

  defp verify_invariant_coverage(spec, expected_invariants) do
    quest_invs = MapSet.new(spec.quests, & &1.invariant)

    missing =
      expected_invariants
      |> Enum.reject(&MapSet.member?(quest_invs, &1))

    if missing == [] do
      []
    else
      ["quests do not cover required invariants: #{inspect(missing)}"]
    end
  end

  defp verify_primary_present(spec) do
    nodes = get_in(spec.topology, [:nodes]) || []

    if Enum.any?(nodes, &(&1.role == :primary)) do
      []
    else
      ["topology must designate at least one :primary node"]
    end
  end
end
