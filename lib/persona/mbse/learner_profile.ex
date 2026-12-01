defmodule Persona.MBSE.LearnerProfile do
  @moduledoc """
  Multi-dimensional learner profile pairing personal interests and sensory
  accessibility preferences with PERSONA's fixed distributed-systems invariants.
  """

  @type sensory_prefs :: %{
          high_contrast: boolean(),
          reduced_motion: boolean(),
          wide_spacing: boolean(),
          pace: :self_paced | :guided,
          show_hints: boolean()
        }

  @type t :: %__MODULE__{
          id: String.t(),
          display_name: String.t(),
          special_interest: atom() | String.t(),
          preferred_theme: atom(),
          sensory: sensory_prefs(),
          mastered_invariants: MapSet.t(Persona.MBSE.Invariants.t())
        }

  defstruct id: "learner-default",
            display_name: "Explorer",
            special_interest: :visual_art,
            preferred_theme: :visual_gallery,
            sensory: %{
              high_contrast: false,
              reduced_motion: true,
              wide_spacing: false,
              pace: :guided,
              show_hints: true
            },
            mastered_invariants: MapSet.new()

  @doc """
  Builds a `LearnerProfile` from attributes, mapping special interests to a
  matching theme when `preferred_theme` is not explicitly provided.
  """
  @spec new(keyword() | map()) :: t()
  def new(attrs \\ %{}) do
    attrs_map = Map.new(attrs)
    interest = Map.get(attrs_map, :special_interest, :visual_art)
    default_theme = theme_for_interest(interest)

    default_sensory = %__MODULE__{}.sensory
    sensory = Map.merge(default_sensory, Map.get(attrs_map, :sensory, %{}))

    %__MODULE__{
      id: Map.get(attrs_map, :id, "learner-#{System.unique_integer([:positive])}"),
      display_name: Map.get(attrs_map, :display_name, "Explorer"),
      special_interest: interest,
      preferred_theme: Map.get(attrs_map, :preferred_theme, default_theme),
      sensory: sensory,
      mastered_invariants: MapSet.new(Map.get(attrs_map, :mastered_invariants, []))
    }
  end

  @doc """
  Maps a learner's special interest to a default SPL theme.
  """
  @spec theme_for_interest(atom()) :: :visual_gallery | :rural_outage
  def theme_for_interest(:community_resilience), do: :rural_outage
  def theme_for_interest(:energy_grids), do: :rural_outage
  def theme_for_interest(:rural_outage), do: :rural_outage
  def theme_for_interest(_interest), do: :visual_gallery
end
