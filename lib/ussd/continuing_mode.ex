defmodule Ussd.ContinuingMode do
  @moduledoc """
  The three ways a session can behave across a dropped call / redial:

    * `:start` - every dial starts a brand-new session (the default).
    * `:continue` - a redial silently resumes wherever the previous session left off.
    * `:confirm` - a redial asks the caller (via a `ContinueState`) whether to resume.
  """

  @type t :: :start | :continue | :confirm

  @values [:start, :continue, :confirm]

  @spec valid?(term()) :: boolean()
  def valid?(mode), do: mode in @values
end
