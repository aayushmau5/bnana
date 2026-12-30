import Config

config :mob_dev,
  mob_dir: Path.join(__DIR__, "deps/mob"),
  platforms: [:ios],
  ios_profile_uuid: System.get_env("MOB_IOS_PROFILE_UUID"),
  project_swift_sources: [
    "ios/BnanaWidgetReloader.swift",
    "ios/BnanaNavigation.swift",
    "ios/BnanaMoreMenu.swift",
    "ios/BnanaLogDate.swift",
    "ios/BnanaBlogEditor.swift",
    "ios/Photos/PhotoEncoder.swift",
    "ios/Photos/PhotoInput.swift"
  ]

config :mob, :plugins, [:mob_camera, :mob_photos, :mob_secure_store]

# Mob's first-party release key, as pinned by mob_new 0.6.35.
release_key = "ed25519:nc56w+1Kx0gIt/4EkHxnMZCKHMzp4+S5kS/HoSzEZkg="

config :mob, :trusted_plugins, %{
  mob_camera: release_key,
  mob_photos: release_key,
  mob_secure_store: release_key
}

if File.exists?(Path.join(__DIR__, "mob.local.exs")), do: import_config("mob.local.exs")
