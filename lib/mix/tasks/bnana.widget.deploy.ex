defmodule Mix.Tasks.Bnana.Widget.Deploy do
  @moduledoc false

  use Mix.Task

  @shortdoc "Builds and deploys bnana with its iOS widget"

  @app_name "Bnana"
  @app_bundle_id "com.aayushmau5.bnana"
  @extension_name "BnanaAnalyticsWidget"
  @extension_bundle_id "com.aayushmau5.bnana.widget"
  @profile_uuid_env "MOB_IOS_PROFILE_UUID"
  @compile {:no_warn_undefined, MobDev.Config}
  @compile {:no_warn_undefined, MobDev.NativeBuild}
  @compile {:no_warn_undefined, MobDev.Release}
  @compile {:no_warn_undefined, MobDev.OtpDownloader}

  @impl Mix.Task
  def run(args) do
    {opts, _, _} = OptionParser.parse(args, switches: [device: :string, restart: :boolean])
    device_id = opts[:device] || MobDev.NativeBuild.detect_physical_ios()
    if is_nil(device_id), do: Mix.raise("Connect an iPhone or pass --device <UDID>")
    # The launcher boots bundled BEAMs. Only restart after embedding the widget.
    deploy_args = Enum.reject(args, &(&1 in ["--restart", "--no-restart"]))
    deploy_args = if opts[:device], do: deploy_args, else: ["--device", device_id | deploy_args]

    validate_native_entitlements!()
    ensure_profiles!()

    with_app_profile!(fn profile ->
      repair_mob_cache_permissions!()
      Mix.Task.run("mob.deploy", ["--native", "--ios", "--no-restart" | deploy_args])

      with_built_extension!(fn extension_path, build_dir ->
        app_path = bundle_app!(build_dir, profile)
        sync_bundle_versions!(app_path, extension_path)

        plugins_path = Path.join(app_path, "PlugIns")
        embedded_extension = Path.join(plugins_path, Path.basename(extension_path))
        File.mkdir_p!(plugins_path)
        File.rm_rf!(embedded_extension)
        File.cp_r!(extension_path, embedded_extension)

        sign!(app_path, embedded_extension)
        install!(app_path, device_id, Keyword.get(opts, :restart, true))
      end)
    end)

    Mix.shell().info("\nBnana and its widgets are installed.")
  end

  # Mob Dev deletes its temporary .app after installation. Repackage the same
  # binary and staged OTP tree in our own directory for the final signature.
  defp bundle_app!(build_dir, profile) do
    binary = Path.join("ios/zig-out", @app_name)
    otp_root = MobDev.OtpDownloader.ios_device_otp_dir()
    config = Keyword.put(mob_config(), :ios_bundle_id, @app_bundle_id)

    case MobDev.NativeBuild.bundle_ios_device_app(binary, otp_root, config, build_dir) do
      {:ok, app_path} ->
        :ok = MobDev.NativeBuild.slim_ios_device_bundle(app_path, config)
        File.cp!(profile.path, Path.join(app_path, "embedded.mobileprovision"))
        app_path

      {:error, reason} ->
        Mix.raise("Could not bundle #{@app_name} for its widgets: #{reason}")
    end
  end

  defp with_built_extension!(callback) do
    MobDev.NativeBuild.with_temp_build_dir("bnana_widget", fn build_dir ->
      command!("xcodebuild", [
        "-project",
        "ios/Provision.xcodeproj",
        "-target",
        @extension_name,
        "-configuration",
        "Debug",
        "-sdk",
        "iphoneos",
        "SYMROOT=#{Path.join(build_dir, "Build/Products")}",
        "OBJROOT=#{Path.join(build_dir, "Build/Intermediates.noindex")}",
        "CODE_SIGNING_ALLOWED=NO",
        "CODE_SIGNING_REQUIRED=NO",
        "build"
      ])

      extension_path =
        Path.join(build_dir, "Build/Products/Debug-iphoneos/#{@extension_name}.appex")

      callback.(extension_path, build_dir)
    end)
  end

  defp sync_bundle_versions!(app_path, extension_path) do
    app_info = Path.join(app_path, "Info.plist")
    extension_info = Path.join(extension_path, "Info.plist")

    for key <- ~w(CFBundleShortVersionString CFBundleVersion) do
      value =
        command!("/usr/libexec/PlistBuddy", ["-c", "Print :#{key}", app_info])
        |> String.trim()

      command!("/usr/libexec/PlistBuddy", [
        "-c",
        "Set :#{key} #{value}",
        extension_info
      ])
    end
  end

  defp sign!(app_path, extension_path) do
    profile = widget_profile!()
    identity = signing_identity!()
    extension_profile_path = profile.path
    File.cp!(extension_profile_path, Path.join(extension_path, "embedded.mobileprovision"))

    app_profile_path = Path.join(app_path, "embedded.mobileprovision")

    signing_dir =
      Path.join(System.tmp_dir!(), "bnana_signing_#{System.unique_integer([:positive])}")

    File.mkdir_p!(signing_dir)

    try do
      extension_entitlements =
        profile_entitlements!(extension_profile_path, "widget", signing_dir)

      app_entitlements = profile_entitlements!(app_profile_path, "app", signing_dir)

      codesign!(extension_path, identity, extension_entitlements)
      codesign!(app_path, identity, app_entitlements)
      verify_signature!(app_path)
    after
      File.rm_rf(signing_dir)
    end
  end

  defp widget_profile! do
    configured_uuid = mob_config()[:ios_widget_profile_uuid]
    profiles = widget_profiles(nil)

    case Enum.find(profiles, &(&1.uuid == configured_uuid)) || newest_profile(profiles) do
      nil ->
        missing_profile!(@extension_bundle_id)

      profile ->
        profile
    end
  end

  defp ensure_profiles! do
    if app_profiles() == [] or widget_profiles(nil) == [] do
      build_dir =
        Path.join(System.tmp_dir!(), "bnana_provision_#{System.unique_integer([:positive])}")

      Mix.shell().info("Refreshing the app and widget Development profiles with Xcode...")

      try do
        command!("xcodebuild", [
          "-project",
          "ios/Provision.xcodeproj",
          "-target",
          "MobProvision",
          "-configuration",
          "Debug",
          "-sdk",
          "iphoneos",
          "SYMROOT=#{Path.join(build_dir, "Build/Products")}",
          "OBJROOT=#{Path.join(build_dir, "Build/Intermediates.noindex")}",
          "-allowProvisioningUpdates",
          "-allowProvisioningDeviceRegistration",
          "build"
        ])
      after
        File.rm_rf(build_dir)
      end

      if app_profiles() == [], do: missing_profile!(@app_bundle_id)
      if widget_profiles(nil) == [], do: missing_profile!(@extension_bundle_id)
    end
  end

  defp with_app_profile!(callback) do
    profile = newest_profile(app_profiles()) || missing_profile!(@app_bundle_id)
    previous_uuid = System.get_env(@profile_uuid_env)
    System.put_env(@profile_uuid_env, profile.uuid)

    try do
      callback.(profile)
    after
      restore_env(@profile_uuid_env, previous_uuid)
    end
  end

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)

  defp app_profiles, do: development_profiles(@app_bundle_id, nil)

  defp widget_profiles(configured_uuid) do
    development_profiles(@extension_bundle_id, configured_uuid)
  end

  defp development_profiles(bundle_id, configured_uuid) do
    provisioning_profile_paths()
    |> Enum.flat_map(fn path ->
      MobDev.Release.parse_mobileprovision(path)
      |> Enum.flat_map(fn profile ->
        case profile_expiration(path) do
          {:ok, expires_at} ->
            if DateTime.after?(expires_at, DateTime.utc_now()) do
              [profile |> Map.put(:path, path) |> Map.put(:expires_at, expires_at)]
            else
              []
            end

          :error ->
            []
        end
      end)
    end)
    |> Enum.filter(fn profile ->
      profile.provisioned_devices? and
        String.ends_with?(profile.app_id, ".#{bundle_id}") and
        (is_nil(configured_uuid) or profile.uuid == configured_uuid)
    end)
  end

  defp profile_expiration(path) do
    with {:ok, data} <- File.read(path),
         [_, timestamp] <-
           Regex.run(~r/<key>ExpirationDate<\/key>\s*<date>([^<]+)<\/date>/, data),
         {:ok, expires_at, 0} <- DateTime.from_iso8601(timestamp) do
      {:ok, expires_at}
    else
      _ -> :error
    end
  end

  defp newest_profile(profiles) do
    Enum.max_by(profiles, &DateTime.to_unix(&1.expires_at), fn -> nil end)
  end

  defp missing_profile!(bundle_id) do
    Mix.raise("""
    No current iOS Development provisioning profile was found for #{bundle_id}.
    Make sure your Apple ID is signed in under Xcode → Settings → Accounts,
    then rerun mix ios.native so Xcode can renew the profile.
    """)
  end

  defp provisioning_profile_paths do
    [
      Path.expand("~/Library/Developer/Xcode/UserData/Provisioning Profiles/*.mobileprovision"),
      Path.expand("~/Library/MobileDevice/Provisioning Profiles/*.mobileprovision")
    ]
    |> Enum.flat_map(&Path.wildcard/1)
  end

  defp repair_mob_cache_permissions! do
    path = MobDev.OtpDownloader.ios_device_otp_dir()
    if File.dir?(path), do: command!("chmod", ["-R", "u+w", path])
  end

  defp profile_entitlements!(profile_path, label, directory) do
    decoded = Path.join(directory, "#{label}_profile.plist")
    entitlements = Path.join(directory, "#{label}_entitlements.plist")

    command!("security", ["cms", "-D", "-i", profile_path, "-o", decoded])
    command!("plutil", ["-extract", "Entitlements", "xml1", "-o", entitlements, decoded])

    validate_app_group!(entitlements, label)
    entitlements
  end

  defp validate_native_entitlements! do
    case Path.wildcard("ios/*.entitlements") do
      [entitlements | _] ->
        validate_app_group!(entitlements, "initial app install")

      [] ->
        Mix.raise(
          "Missing ios/Bnana.entitlements; refusing a deploy that could remove Last time’s shared storage."
        )
    end
  end

  defp validate_app_group!(entitlements, label) do
    case command("/usr/libexec/PlistBuddy", [
           "-c",
           "Print :com.apple.security.application-groups",
           entitlements
         ]) do
      {groups, 0} when is_binary(groups) ->
        groups = groups |> String.split("\n") |> Enum.map(&String.trim/1)

        if "group.com.aayushmau5.bnana" in groups do
          entitlements
        else
          missing_app_group!(label)
        end

      _ ->
        missing_app_group!(label)
    end
  end

  defp missing_app_group!(label) do
    Mix.raise("The #{label} entitlements do not include group.com.aayushmau5.bnana")
  end

  defp signing_identity! do
    case mob_config()[:ios_sign_identity] do
      identity when is_binary(identity) ->
        identity

      nil ->
        {output, 0} = command("security", ["find-identity", "-v", "-p", "codesigning"])

        identities =
          Regex.scan(~r/\d+\) [0-9A-F]+ "([^"]*Apple Development[^"]*)"/, output)
          |> Enum.map(fn [_, identity] -> identity end)
          |> Enum.uniq()

        case identities do
          [identity] ->
            identity

          [] ->
            Mix.raise("No Apple Development signing identity was found")

          _many ->
            Mix.raise("Multiple signing identities found; set ios_sign_identity in mob.exs")
        end
    end
  end

  defp codesign!(path, identity, entitlements) do
    command!("codesign", [
      "--force",
      "--sign",
      identity,
      "--entitlements",
      entitlements,
      "--timestamp=none",
      "--generate-entitlement-der",
      path
    ])
  end

  defp verify_signature!(app_path) do
    command!("codesign", ["--verify", "--deep", "--strict", "--verbose=2", app_path])
  end

  defp install!(app_path, device_id, restart?) do
    app = Path.expand(app_path)
    receipt = Path.join(Path.dirname(app), "bnana-install.json")

    command!("xcrun", [
      "devicectl",
      "device",
      "install",
      "app",
      "--device",
      device_id,
      app,
      "--json-output",
      receipt
    ])

    # The bundle goes away with the temporary build directory. Keep the last
    # successful install available to the opt-in per-user renewal job.
    if File.regular?(Path.expand("~/Library/LaunchAgents/com.aayushmau5.bnana.renew.plist")) do
      command!("/usr/bin/python3", [
        "-I",
        "-B",
        "scripts/bnana_renew.py",
        "track",
        app,
        receipt
      ])
    end

    if restart? do
      command!("xcrun", [
        "devicectl",
        "device",
        "process",
        "launch",
        "--terminate-existing",
        "--device",
        device_id,
        @app_bundle_id
      ])
    end
  end

  defp command!(executable, args) do
    case command(executable, args) do
      {output, 0} -> output
      {output, status} -> Mix.raise("#{executable} failed (#{status}):\n#{output}")
    end
  end

  defp command(executable, args) do
    System.cmd(executable, args, stderr_to_stdout: true)
  end

  defp mob_config do
    MobDev.Config.load_mob_config()
  end
end
