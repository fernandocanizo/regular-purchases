defmodule RegularPurchases.Version do
  @moduledoc """
  The app's version, read from the one place it is written.

  `mix.exs` holds it. `Application.spec/2` reads back what the compiler put in
  the `.app` file, so this cannot drift from the build the user is actually
  running — which a second copy written out as a module attribute string
  eventually would.

  Android's two version fields are deliberately *not* this:

    * `versionName` in `android/app/build.gradle` is read out of `mix.exs` at
      configure time, so it follows along.
    * `versionCode` stays a literal integer there, owned by
      `mix mob.republish --android`, which rewrites it with the regex
      `\\bversionCode\\s+(\\d+)` and raises on anything that is not a bare
      number. It counts uploads to Play, not releases of this app, so tying it
      to the semantic version would be wrong as well as broken.
  """

  @fallback "0.0.0"

  @doc """
  The current version, as a string such as `"0.1.0"`.

  Falls back to `#{@fallback}` only if the application is not loaded, which
  happens in no normal run of the app and means "I genuinely do not know"
  rather than "this is version zero".
  """
  @spec current() :: String.t()
  def current do
    case Application.spec(:regular_purchases, :vsn) do
      nil -> @fallback
      vsn -> List.to_string(vsn)
    end
  end
end
