defmodule Persona.MBSE.ThemeCatalog do
  @moduledoc """
  Built-in Software Product Line (SPL) configurations for PERSONA.

  Provides two contrasting themed scenarios backed by identical distributed-systems
  learning invariants:
  - `:visual_gallery` (Visual Gallery Synchronization)
  - `:rural_outage` (Rural Outage Routing)
  """

  alias Persona.MBSE.{Invariants, ScenarioSpec}

  @themes [
    %{
      id: :visual_gallery,
      name: "Visual Gallery Synchronization",
      tagline: "Keep digital art exhibitions synchronized across gallery wings.",
      audience_note: "Tailored for visual artists and pattern-focused learners."
    },
    %{
      id: :rural_outage,
      name: "Rural Outage Routing",
      tagline: "Maintain resilient community microgrid routing during storms.",
      audience_note: "Tailored for community resilience and infrastructure learners."
    },
    %{
      id: :coral_reef,
      name: "Coral Reef Telemetry",
      tagline: "Synchronize acoustic reef buoys during ocean surges.",
      audience_note: "Tailored for marine science and environmental learners."
    }
  ]

  @doc """
  Lists metadata for all built-in SPL themes.
  """
  @spec list_themes() :: [map()]
  def list_themes, do: @themes

  @doc """
  Builds a `ScenarioSpec` for the requested theme (`:visual_gallery`, `:rural_outage`,
  or `:coral_reef`). Defaults to `:visual_gallery` for unrecognized themes.
  """
  @spec get_scenario(atom()) :: ScenarioSpec.t()
  def get_scenario(:coral_reef) do
    path = Path.join(Application.app_dir(:persona, "priv/scenarios"), "coral_reef.json")

    fallback_path =
      if File.exists?(path), do: path, else: "priv/scenarios/coral_reef.json"

    {:ok, spec} = Persona.MBSE.SchemaLoader.load_file(fallback_path)
    spec
  end

  def get_scenario(:rural_outage) do
    %ScenarioSpec{
      id: "spl-rural-outage-v1",
      version: "1.0.0",
      theme_id: :rural_outage,
      title: "Rural Outage Routing",
      summary:
        "Coordinate microgrid power & telemetry routing across rural Alaska stations despite line storms and generator resets.",
      learning_invariants: Invariants.all(),
      accessibility_profile: %{
        high_contrast_supported: true,
        reduced_motion_supported: true,
        screen_reader_labels: true,
        plain_language_summaries: true
      },
      topology: %{
        nodes: [
          %{id: "fairbanks-hub", label: "Fairbanks Control Hub", role: :primary},
          %{id: "yukon-relay", label: "Yukon River Relay", role: :replica},
          %{id: "denali-outpost", label: "Denali Outpost", role: :replica}
        ],
        links: [
          {"fairbanks-hub", "yukon-relay"},
          {"yukon-relay", "denali-outpost"},
          {"fairbanks-hub", "denali-outpost"}
        ]
      },
      initial_state: %{
        "primary_feeder" => "Hydro Line A",
        "battery_reserve" => "85% Charged"
      },
      domain_mapping: %{
        node_label: "Relay Station",
        state_label: "Routing Table",
        key_label: "Circuit Key",
        value_label: "Active Route / Status",
        partition_label: "Storm Line Break",
        crash_label: "Generator Trip",
        reconcile_label: "Resync Grid Tables"
      },
      quests: [
        %{
          id: "q-message-passing",
          invariant: :message_passing,
          action: :replicate_write,
          prompt: "Dispatch a routing update from a healthy station and verify all peers receive it.",
          hint: "Select any healthy station and publish a new Circuit Key / Route value."
        },
        %{
          id: "q-fault-tolerance",
          invariant: :fault_tolerance,
          action: :crash_and_recover,
          prompt: "Trigger a Generator Trip on one station and observe its OTP supervisor restart it.",
          hint: "Click 'Trip Generator' on a replica station; watch its Process ID change upon recovery."
        },
        %{
          id: "q-network-partition",
          invariant: :network_partition,
          action: :partition_and_diverge,
          prompt: "Simulate a Storm Line Break separating one station, then publish an update.",
          hint: "Activate a network partition, then write a route update so the isolated station falls behind."
        },
        %{
          id: "q-state-reconciliation",
          invariant: :state_reconciliation,
          action: :heal_and_reconcile,
          prompt: "Restore the storm-damaged link and reconcile all routing tables to convergence.",
          hint: "Click 'Heal Links' and then 'Resync Grid Tables' so every station agrees."
        }
      ]
    }
  end

  def get_scenario(_visual_gallery) do
    %ScenarioSpec{
      id: "spl-visual-gallery-v1",
      version: "1.0.0",
      theme_id: :visual_gallery,
      title: "Visual Gallery Synchronization",
      summary:
        "Synchronize curated artwork plaques, palettes, and lighting cues across connected museum wings.",
      learning_invariants: Invariants.all(),
      accessibility_profile: %{
        high_contrast_supported: true,
        reduced_motion_supported: true,
        screen_reader_labels: true,
        plain_language_summaries: true
      },
      topology: %{
        nodes: [
          %{id: "north-wing", label: "North Wing Gallery", role: :primary},
          %{id: "atrium", label: "Central Atrium", role: :replica},
          %{id: "east-studio", label: "East Studio", role: :replica}
        ],
        links: [
          {"north-wing", "atrium"},
          {"atrium", "east-studio"},
          {"north-wing", "east-studio"}
        ]
      },
      initial_state: %{
        "featured_canvas" => "Tidepool Mosaic",
        "exhibit_palette" => "Cobalt & Ochre"
      },
      domain_mapping: %{
        node_label: "Gallery Room",
        state_label: "Exhibit Catalog",
        key_label: "Exhibit Slot",
        value_label: "Artwork / Palette",
        partition_label: "Corridor Closed",
        crash_label: "Display Reset",
        reconcile_label: "Curate & Sync Wings"
      },
      quests: [
        %{
          id: "q-message-passing",
          invariant: :message_passing,
          action: :replicate_write,
          prompt: "Publish a new artwork or palette update and confirm all gallery rooms display it.",
          hint: "Choose a healthy gallery room and update an Exhibit Slot."
        },
        %{
          id: "q-fault-tolerance",
          invariant: :fault_tolerance,
          action: :crash_and_recover,
          prompt: "Simulate a Display Reset on one room and watch OTP supervision bring it back online.",
          hint: "Trigger 'Display Reset' on a replica room and verify a new Process ID appears."
        },
        %{
          id: "q-network-partition",
          invariant: :network_partition,
          action: :partition_and_diverge,
          prompt: "Close a gallery corridor (network partition) and update an exhibit while isolated.",
          hint: "Create a partition first, then publish an update to observe state divergence."
        },
        %{
          id: "q-state-reconciliation",
          invariant: :state_reconciliation,
          action: :heal_and_reconcile,
          prompt: "Reopen the corridor and synchronize every gallery wing's exhibit catalog.",
          hint: "Click 'Heal Links' and then 'Curate & Sync Wings' to reach full convergence."
        }
      ]
    }
  end
end
