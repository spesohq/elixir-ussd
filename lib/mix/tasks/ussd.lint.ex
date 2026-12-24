defmodule Mix.Tasks.Ussd.Lint do
  @shortdoc "Checks a USSD flow for dead ends, broken transitions, and duplicate matches"

  @moduledoc """
      mix ussd.lint
      mix ussd.lint MyApp.Ussd.States.Welcome
      mix ussd.lint --strict

  With no arguments, discovers every compiled module under `config :ussd, :namespace`
  that flags itself `initial: true` (see `use Ussd.State`) and walks from there. Pass
  one or more state modules explicitly to lint a specific flow (or one whose entry
  points aren't flagged initial). If your flow starts with an action, pass that action.

  An action chooses its next screen in code. When a flow passes through one, the screens
  that cannot be followed are still checked, and reported as not reached.

  `--strict` makes warnings (not just errors) fail the command.
  """

  use Mix.Task

  alias Ussd.FlowIntrospection

  @switches [strict: :boolean]
  @dead_end "Has no transition/2, back/1 or terminate/0. Reaching this state will always raise Ussd.Exceptions.NextStateNotFoundError."

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("compile")
    {opts, argv} = OptionParser.parse!(args, strict: @switches)

    roots =
      case argv do
        [] -> Enum.filter(discover_states(), &initial_state?/1)
        names -> Enum.map(names, &Module.concat([&1]))
      end

    if roots == [] do
      Mix.raise("""
      No root states were given, and none could be discovered automatically under the \
      "ussd.namespace" config (currently #{inspect(Ussd.Generators.namespace())}). \
      Pass one or more state or action modules explicitly, e.g. mix ussd.lint MyApp.Ussd.States.Welcome\
      """)
    end

    {errors, warnings, reached_count} = check(roots)

    report(errors, warnings, reached_count)

    cond do
      errors != [] -> System.halt(1)
      opts[:strict] && warnings != [] -> System.halt(1)
      true -> :ok
    end
  end

  @doc false
  @spec check([module()]) :: {[{module(), String.t()}], [{module(), String.t()}], non_neg_integer()}
  def check(roots) do
    {errors, warnings, visited} =
      Enum.reduce(roots, {[], [], MapSet.new()}, fn root, {errors, warnings, visited} ->
        walk(root, visited, errors, warnings)
      end)

    warnings = Enum.reduce(roots, warnings, &check_root/2)

    unreached = Enum.reject(discover_states(), &(MapSet.member?(visited, &1) or continue_state?(&1)))
    reached_count = MapSet.size(visited)

    warnings =
      Enum.reduce(unreached, warnings, fn module, warnings ->
        message =
          "Not reached from the given root state(s). Remove it if unused, or pass its own " <>
            "entry point to mix ussd.lint if it belongs to a separate flow."

        [{module, message} | warnings]
      end)

    # An action chooses its next screen in code, so the walk cannot follow it to the screens behind it.
    {errors, warnings, _visited} =
      if Enum.any?(visited, &action?/1) do
        Enum.reduce(unreached, {errors, warnings, visited}, fn module, {errors, warnings, visited} ->
          walk(module, visited, errors, warnings)
        end)
      else
        {errors, warnings, visited}
      end

    {Enum.reverse(errors), Enum.reverse(warnings), reached_count}
  end

  defp walk(module, visited, errors, warnings) do
    cond do
      MapSet.member?(visited, module) ->
        {errors, warnings, visited}

      not Code.ensure_loaded?(module) ->
        {[{module, "Module does not exist."} | errors], warnings, MapSet.put(visited, module)}

      not FlowIntrospection.routable_module?(module) ->
        {[{module, "Does not implement Ussd.State or Ussd.Action."} | errors], warnings, MapSet.put(visited, module)}

      action?(module) ->
        {errors, warnings, MapSet.put(visited, module)}

      true ->
        lint_state(module, MapSet.put(visited, module), errors, warnings)
    end
  end

  defp action?(module) do
    FlowIntrospection.action_module?(module) and not FlowIntrospection.state_module?(module)
  end

  defp lint_state(module, visited, errors, warnings) do
    transitions = module.__transitions__()
    back = module.__back__()
    terminate? = module.__terminate__?()

    # The answer on a `continue: true` state is read by its confirm/0 function, not by rules.
    dead_end? = transitions == [] and back == nil and not terminate? and not continue_state?(module)
    errors = if dead_end?, do: [{module, @dead_end} | errors], else: errors

    errors =
      for {macro, decision} <- decisions(module), not FlowIntrospection.decision?(decision), reduce: errors do
        errors ->
          [{module, "#{macro} decision #{inspect(decision)} does not implement Ussd.Decision."} | errors]
      end

    Enum.reduce(transitions, {%{}, errors, warnings, visited}, &check_transition(module, &1, &2))
    |> then(fn {_seen, errors, warnings, visited} -> {errors, warnings, visited} end)
  end

  defp decisions(module) do
    transitions = for {decision, _to, _callback} <- module.__transitions__(), do: {"transition/2", decision}
    back = with {decision, _callback} <- module.__back__(), do: [{"back/2", decision}]
    truncate = with {_limit, _ending, more} <- module.__truncate__(), do: [{"truncate/1", more}]

    paginate =
      with {next, previous, _callback} <- module.__paginate__() do
        for decision <- [next, previous], decision != nil, do: {"paginate/1", decision}
      end

    Enum.concat([transitions, back || [], truncate || [], paginate || []])
  end

  # Every other screen is opened from one that back can return to.
  defp check_root(module, warnings) do
    if FlowIntrospection.state_module?(module) and only_back?(module) do
      message =
        "Only has back/1, with no transition/2 or terminate/0. As the first screen it has nothing to " <>
          "go back to, so any answer raises NextStateNotFoundError."

      [{module, message} | warnings]
    else
      warnings
    end
  end

  defp only_back?(module) do
    module.__transitions__() == [] and module.__back__() != nil and not module.__terminate__?()
  end

  defp check_transition(module, {decision, to, _callback}, {seen, errors, warnings, visited}) do
    key = FlowIntrospection.describe_decision(decision)

    warnings =
      case seen do
        %{^key => existing_to} ->
          message =
            "Duplicate transition match #{key}. Only the first-declared transition (to #{inspect(existing_to)}) " <>
              "can ever trigger; the one to #{inspect(to)} is unreachable."

          [{module, message} | warnings]

        _no_conflict ->
          warnings
      end

    seen = Map.put_new(seen, key, to)

    cond do
      not Code.ensure_loaded?(to) ->
        {seen, [{module, "transition/2 target #{inspect(to)} does not exist."} | errors], warnings, visited}

      not FlowIntrospection.routable_module?(to) ->
        message = "transition/2 target #{inspect(to)} does not implement Ussd.State or Ussd.Action."
        {seen, [{module, message} | errors], warnings, visited}

      true ->
        {errors, warnings, visited} = walk(to, visited, errors, warnings)
        {seen, errors, warnings, visited}
    end
  end

  defp initial_state?(module), do: function_exported?(module, :__initial__?, 0) and module.__initial__?()
  defp continue_state?(module), do: function_exported?(module, :__continue__?, 0) and module.__continue__?()

  defp discover_states do
    namespace = Ussd.Generators.namespace()

    for module <- compiled_modules(),
        String.starts_with?(inspect(module), namespace <> "."),
        Code.ensure_loaded?(module),
        FlowIntrospection.state_module?(module) do
      module
    end
  end

  # Modules load lazily, so the code server alone does not know about every state yet.
  defp compiled_modules do
    app = Mix.Project.config()[:app]
    if app, do: Application.load(app)

    loaded = Enum.map(:code.all_loaded(), fn {module, _path} -> module end)

    Enum.uniq((app && Application.spec(app, :modules) || []) ++ loaded)
  end

  defp report(errors, warnings, visited_count) do
    if errors != [] do
      Mix.shell().info("")
      Mix.shell().info([:red, :bright, "Errors:"])
      Enum.each(errors, fn {module, message} -> Mix.shell().info([:red, "  x ", :reset, "#{inspect(module)}: #{message}"]) end)
    end

    if warnings != [] do
      Mix.shell().info("")
      Mix.shell().info([:yellow, :bright, "Warnings:"])
      Enum.each(warnings, fn {module, message} -> Mix.shell().info([:yellow, "  ! ", :reset, "#{inspect(module)}: #{message}"]) end)
    end

    Mix.shell().info("")

    if errors == [] and warnings == [] do
      Mix.shell().info("No issues found across #{visited_count} reachable state(s).")
    else
      Mix.shell().info("#{visited_count} reachable state(s), #{length(errors)} error(s), #{length(warnings)} warning(s).")
    end
  end
end
