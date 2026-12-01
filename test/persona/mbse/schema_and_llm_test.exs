defmodule Persona.MBSE.SchemaAndLLMTest do
  use ExUnit.Case, async: true

  alias Persona.MBSE.{
    DeterministicGenerator,
    Invariants,
    LearnerProfile,
    LLMAdapter,
    ScenarioSpec,
    SchemaLoader,
    SILoop,
    ThemeCatalog
  }

  test "all built-in JSON scenarios in priv/scenarios parse and pass ScenarioSpec.validate/1" do
    files = SchemaLoader.list_builtin_files()
    assert length(files) >= 3

    Enum.each(files, fn file ->
      assert {:ok, spec} = SchemaLoader.load_file(file)
      assert :ok == ScenarioSpec.validate(spec)

      # JSON round-trip
      json = SchemaLoader.to_json(spec)
      assert {:ok, reparsed} = SchemaLoader.from_json(json)
      assert :ok == ScenarioSpec.validate(reparsed)
    end)
  end

  test "DeterministicGenerator synthesizes custom interest scenarios" do
    profile =
      LearnerProfile.new(
        id: "custom-1",
        special_interest: "astronomy",
        preferred_theme: :custom
      )

    assert {:ok, spec, report} = SILoop.run(profile, generator: DeterministicGenerator)
    assert report.attempts == 1
    assert spec.theme_id == :custom
    assert spec.title =~ "Astronomy"
    assert :ok == ScenarioSpec.validate(spec)
  end

  test "LLMAdapter falls back to DeterministicGenerator when credentials are unset" do
    profile = LearnerProfile.new(preferred_theme: :rural_outage)

    assert {:ok, spec} =
             LLMAdapter.generate_with_opts(profile, Invariants.all(), [], 1,
               endpoint: nil,
               api_key: nil
             )

    assert spec.theme_id == :rural_outage
  end

  test "LLMAdapter parses remote OpenAI-compatible JSON responses and refines on feedback" do
    profile = LearnerProfile.new(preferred_theme: :coral_reef)
    valid_json = ThemeCatalog.get_scenario(:coral_reef) |> SchemaLoader.to_json()

    invalid_json =
      ThemeCatalog.get_scenario(:coral_reef)
      |> Map.update!(:topology, &%{&1 | links: []})
      |> SchemaLoader.to_json()

    mock_http = fn _url, _headers, body ->
      decoded = Jason.decode!(body)
      user_prompt = decoded["messages"] |> Enum.at(1) |> Map.fetch!("content")

      content =
        if String.contains?(user_prompt, "Previous verification errors") do
          valid_json
        else
          invalid_json
        end

      resp = Jason.encode!(%{choices: [%{message: %{content: content}}]})
      {:ok, 200, resp}
    end

    assert {:ok, spec1} =
             LLMAdapter.generate_with_opts(profile, Invariants.all(), [], 1,
               endpoint: "https://si.example.test/v1/chat/completions",
               api_key: "test-key",
               http_post: mock_http
             )

    assert {:error, _errs} = ScenarioSpec.validate(spec1)

    assert {:ok, spec2} =
             LLMAdapter.generate_with_opts(
               profile,
               Invariants.all(),
               ["topology graph must be connected"],
               2,
               endpoint: "https://si.example.test/v1/chat/completions",
               api_key: "test-key",
               http_post: mock_http
             )

    assert :ok == ScenarioSpec.validate(spec2)
  end
end
