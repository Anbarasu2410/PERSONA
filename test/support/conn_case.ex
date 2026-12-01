defmodule PersonaWeb.ConnCase do
  @moduledoc """
  Test case template for Phoenix endpoint and LiveView integration tests.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint PersonaWeb.Endpoint

      use PersonaWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
      import PersonaWeb.ConnCase
    end
  end

  setup _tags do
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
