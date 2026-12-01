defmodule Persona.MBSE.LLMAdapter do
  @moduledoc """
  Pluggable Super Intelligence (SI) / LLM adapter implementing
  `Persona.MBSE.ScenarioGenerator`.

  Calls any OpenAI-compatible JSON chat completions endpoint configured via
  `PERSONA_SI_ENDPOINT` and `PERSONA_SI_API_KEY` (or explicit options) using
  Erlang's built-in `:httpc`, parses the structured JSON into `ScenarioSpec` via
  `Persona.MBSE.SchemaLoader`, and feeds prior verification diagnostics on retries.

  When no endpoint/API key is configured, falls back cleanly to
  `Persona.MBSE.DeterministicGenerator` unless `require_remote: true` is set.
  """

  @behaviour Persona.MBSE.ScenarioGenerator

  alias Persona.MBSE.{
    DeterministicGenerator,
    Invariants,
    LearnerProfile,
    ScenarioSpec,
    SchemaLoader
  }

  @type http_post_fn ::
          (url :: String.t(), headers :: [{String.t(), String.t()}], body :: String.t() ->
             {:ok, non_neg_integer(), String.t()} | {:error, term()})

  @impl true
  @spec generate(LearnerProfile.t(), [Invariants.t()], [String.t()], pos_integer()) ::
          {:ok, ScenarioSpec.t()} | {:error, term()}
  def generate(%LearnerProfile{} = profile, invariants, feedback, attempt) do
    generate_with_opts(profile, invariants, feedback, attempt, [])
  end

  @doc """
  Same as `generate/4` with injectable `:endpoint`, `:api_key`, `:model`,
  `:http_post`, and `:require_remote` options for deterministic testing.
  """
  @spec generate_with_opts(
          LearnerProfile.t(),
          [Invariants.t()],
          [String.t()],
          pos_integer(),
          keyword()
        ) :: {:ok, ScenarioSpec.t()} | {:error, term()}
  def generate_with_opts(%LearnerProfile{} = profile, invariants, feedback, attempt, opts) do
    endpoint = Keyword.get(opts, :endpoint) || System.get_env("PERSONA_SI_ENDPOINT")
    api_key = Keyword.get(opts, :api_key) || System.get_env("PERSONA_SI_API_KEY")
    require_remote = Keyword.get(opts, :require_remote, false)

    cond do
      is_binary(endpoint) and endpoint != "" and is_binary(api_key) and api_key != "" ->
        call_remote(endpoint, api_key, profile, invariants, feedback, attempt, opts)

      require_remote ->
        {:error, :missing_si_credentials}

      true ->
        DeterministicGenerator.generate(profile, invariants, feedback, attempt)
    end
  end

  defp call_remote(endpoint, api_key, profile, invariants, feedback, attempt, opts) do
    model = Keyword.get(opts, :model, System.get_env("PERSONA_SI_MODEL") || "gpt-4o-mini")
    http_post = Keyword.get(opts, :http_post, &default_http_post/3)

    prompt = build_prompt(profile, invariants, feedback, attempt)

    payload =
      Jason.encode!(%{
        model: model,
        response_format: %{type: "json_object"},
        messages: [
          %{
            role: "system",
            content:
              "You synthesize valid PERSONA MBSE/SPL distributed-systems serious-game JSON specs."
          },
          %{role: "user", content: prompt}
        ]
      })

    headers = [
      {"authorization", "Bearer #{api_key}"},
      {"content-type", "application/json"}
    ]

    with {:ok, status, resp_body} when status in 200..299 <- http_post.(endpoint, headers, payload),
         {:ok, decoded} <- Jason.decode(resp_body),
         {:ok, content_json} <- extract_content(decoded) do
      SchemaLoader.from_json(content_json)
    else
      {:ok, status, resp_body} -> {:error, {:http_status, status, resp_body}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp extract_content(%{"choices" => [%{"message" => %{"content" => content}} | _]})
       when is_binary(content) do
    {:ok, content}
  end

  defp extract_content(%{"id" => _, "topology" => _} = direct_spec) do
    {:ok, Jason.encode!(direct_spec)}
  end

  defp extract_content(_other), do: {:error, :unexpected_si_response_shape}

  defp build_prompt(profile, invariants, feedback, attempt) do
    inv_names = Enum.map_join(invariants, ", ", &Atom.to_string/1)

    feedback_section =
      case feedback do
        [] -> "None (initial synthesis)."
        errs -> "Previous verification errors to fix:\n- " <> Enum.join(errs, "\n- ")
      end

    """
    Attempt #{attempt}. Generate a PERSONA ScenarioSpec JSON object for:
    - Learner display_name: #{profile.display_name}
    - Special interest: #{profile.special_interest}
    - Preferred theme: #{profile.preferred_theme}
    - Required invariants: #{inv_names}
    - Accessibility requirements: high_contrast_supported=true, reduced_motion_supported=true, screen_reader_labels=true
    #{feedback_section}
    """
  end

  defp default_http_post(url, headers, body) do
    charlist_url = String.to_charlist(url)

    charlist_headers =
      Enum.map(headers, fn {k, v} -> {String.to_charlist(k), String.to_charlist(v)} end)

    request = {charlist_url, charlist_headers, ~c"application/json", body}

    case :httpc.request(:post, request, [timeout: 15_000], body_format: :binary) do
      {:ok, {{_proto, status, _reason}, _resp_headers, resp_body}} ->
        {:ok, status, resp_body}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
