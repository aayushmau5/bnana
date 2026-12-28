import Config

config :mob_dev,
  mob_dir: Path.join(__DIR__, "deps/mob"),
  platforms: [:ios],
  ios_profile_uuid: System.get_env("MOB_IOS_PROFILE_UUID"),
  project_swift_sources: ["ios/BnanaWidgetReloader.swift", "ios/BnanaNavigation.swift"],
  static_nifs: [%{module: :bnana_photos_nif, archs: [:ios]}]

config :mob, :plugins, [:mob_camera]

# Mob's first-party release key, as pinned by mob_new 0.6.35.
config :mob, :trusted_plugins, %{
  mob_camera: "ed25519:nc56w+1Kx0gIt/4EkHxnMZCKHMzp4+S5kS/HoSzEZkg="
}

if File.exists?(Path.join(__DIR__, "mob.local.exs")), do: import_config("mob.local.exs")
