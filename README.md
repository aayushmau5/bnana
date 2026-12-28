# bnana

Personal app using Elixir & [Mob](https://mobframework.com/)

Use Elixir 1.19 or newer, Zig 0.17.0 and the full Xcode toolchain. Run `mix deps.get` before building. Machine-specific Mob settings can go in the ignored `mob.local.exs`.

The iOS Analytics and Last time widgets are included by the normal physical-device build:

```sh
mix ios.native
```

On the first build, Xcode automatically creates Development provisioning profiles for `com.aayushmau5.bnana` and `com.aayushmau5.bnana.widget`, both with the `group.com.aayushmau5.bnana` App Group. Your Apple ID must be added in Xcode.

<img width="446" height="934" alt="image" src="https://github.com/user-attachments/assets/ad6d98ed-331e-4159-8998-13c9d98f5b79" />
<img width="436" height="918" alt="image" src="https://github.com/user-attachments/assets/673c1f6e-c444-462c-9f57-e77126449f27" />
