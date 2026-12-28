defmodule Bnana.Theme do
  @moduledoc "Dark grouped lists and system controls, with custom faces for reading and code."

  @doc "Returns Bnana's application theme."
  @spec theme() :: Mob.Theme.t()
  def theme do
    Mob.Theme.build(
      primary: 0xFF0A84FF,
      on_primary: 0xFFFFFFFF,
      secondary: 0xFFFF9F0A,
      on_secondary: 0xFF000000,
      background: 0xFF000000,
      on_background: 0xFFFFFFFF,
      surface: 0xFF1C1C1E,
      surface_raised: 0xFF2C2C2E,
      on_surface: 0xFFFFFFFF,
      muted: 0xFFAEAEB2,
      error: 0xFFFF453A,
      on_error: 0xFFFFFFFF,
      border: 0xFF38383A,
      radius_sm: 6,
      radius_md: 14,
      radius_lg: 18,
      radius_pill: 100,
      fonts: %{
        default: "sans-serif",
        reading: Mob.Theme.font("IBMPlexSans", from_file: "priv/fonts/IBMPlexSans.ttf"),
        italic:
          Mob.Theme.font("IBMPlexSans-Italic", from_file: "priv/fonts/IBMPlexSans-Italic.ttf"),
        mono: Mob.Theme.font("FiraCode-Regular", from_file: "priv/fonts/FiraCode-Regular.ttf")
      },
      type_scale: 1.0,
      space_scale: 1.0,
      glass: false
    )
  end
end
