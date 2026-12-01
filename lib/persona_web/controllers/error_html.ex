defmodule PersonaWeb.ErrorHTML do
  @moduledoc """
  Accessible HTML error fallback responses.
  """

  use PersonaWeb, :html

  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
