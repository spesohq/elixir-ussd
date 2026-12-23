defmodule Ussd.Context do
  @moduledoc """
  The per-request context for a USSD interaction: who is dialing in (`uid`), which
  group/session the request belongs to (`gid`), what they typed (`input`), and any
  extra values the caller wants states/actions to see (`bag`).
  """

  alias Ussd.Exceptions.{GlobalIdentifierEmptyError, UniqueIdentifierEmptyError}

  @enforce_keys [:uid, :gid, :input]
  defstruct uid: nil, gid: nil, input: "", bag: %{}, store: nil

  @type t :: %__MODULE__{
          uid: String.t(),
          gid: String.t(),
          input: String.t(),
          bag: map(),
          store: module() | nil
        }

  @doc """
  Builds a new context. Raises if `uid` or `gid` is empty, mirroring the guarantees
  callers need: every session must be uniquely and group-addressable.
  """
  @spec new(String.t(), String.t(), String.t() | nil) :: t()
  def new(uid, gid, input) do
    if byte_size(uid) == 0, do: raise(UniqueIdentifierEmptyError)
    if byte_size(gid) == 0, do: raise(GlobalIdentifierEmptyError)

    %__MODULE__{uid: uid, gid: gid, input: input || ""}
  end

  @doc """
  Attaches arbitrary extra values (e.g. the phone's network, a request header) that
  `render/1`, `c:Ussd.Action.execute/1` and `transition`/`back`/`paginate` callbacks
  can read back via `get/2`. Replaces any bag set previously - it isn't merged.
  """
  @spec with_bag(t(), map()) :: t()
  def with_bag(%__MODULE__{} = context, bag) when is_map(bag) do
    %{context | bag: bag}
  end

  @doc """
  The session's unique identifier. It changes on every redial, except that states,
  actions and callbacks in a resumed session see the identifier it started with, so
  values saved before the call dropped are still found.
  """
  @spec uid(t()) :: String.t()
  def uid(%__MODULE__{uid: uid}), do: uid

  @doc "The identifier shared across a caller's redials (typically their phone number)."
  @spec gid(t()) :: String.t()
  def gid(%__MODULE__{gid: gid}), do: gid

  @doc "What the caller typed for this request. An empty string on the very first request of a session."
  @spec input(t()) :: String.t()
  def input(%__MODULE__{input: input}), do: input

  @doc "Reads a value out of the bag set via `with_bag/2`, or `nil` if `key` isn't present."
  @spec get(t(), term()) :: term()
  def get(%__MODULE__{bag: bag}, key), do: Map.get(bag, key)
end
