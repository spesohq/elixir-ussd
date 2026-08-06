defmodule Ussd.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [Ussd.Cache.ETS]

    Supervisor.start_link(children, strategy: :one_for_one, name: Ussd.Supervisor)
  end
end
