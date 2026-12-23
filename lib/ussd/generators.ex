defmodule Ussd.Generators do
  @moduledoc false

  @spec namespace() :: String.t()
  def namespace do
    case Application.get_env(:ussd, :namespace) do
      nil -> default_namespace()
      module when is_atom(module) -> inspect(module)
      name -> name
    end
  end

  defp default_namespace do
    app = Mix.Project.config()[:app] || Mix.raise("mix ussd.gen.* must be run inside a Mix project")
    "#{Macro.camelize(to_string(app))}.Ussd"
  end

  @spec module_name(String.t(), String.t()) :: String.t()
  def module_name(subfolder, name), do: "#{namespace()}.#{subfolder}.#{Macro.camelize(name)}"

  @spec target_path(String.t(), String.t()) :: String.t()
  def target_path(subfolder, name) do
    Path.join(["lib", Macro.underscore(namespace()), Macro.underscore(subfolder), "#{Macro.underscore(name)}.ex"])
  end

  @spec single_argument!([String.t()], String.t()) :: String.t()
  def single_argument!([name], _error), do: name
  def single_argument!(_argv, error), do: Mix.raise(error)

  @spec generate(String.t(), String.t(), keyword(), boolean()) :: :ok
  def generate(template, target_path, assigns, force? \\ false) do
    if File.exists?(target_path) and not force? do
      Mix.raise("#{target_path} already exists. Pass --force to overwrite it, or choose a different name.")
    end

    source = Application.app_dir(:ussd, ["priv", "templates", template])
    contents = EEx.eval_file(source, assigns: assigns)

    target_path |> Path.dirname() |> File.mkdir_p!()
    File.write!(target_path, contents)

    Mix.shell().info([:green, "* creating ", :reset, target_path])
  end
end
