# Games

Per-game settings that Steam Cloud doesn't sync. Saves themselves are in
Steam Cloud.

## Steam launch options and Proton

Steam keeps these in files it rewrites constantly (`userdata/<id>/config/localconfig.vdf`
and `config/config.vdf`), so they're recorded here and re-entered by hand after a
reinstall: game → Properties → General (launch options) and → Compatibility (Proton).

| Game | App ID | Launch options | Proton |
|---|---|---|---|
| Warhammer 40,000: Space Marine 2 | 2183900 | `PROTON_VKD3D_LOWLATENCY=1 PROTON_FSR4_UPGRADE=1 gamemoderun %command%` | GE-Proton |
| CONTROL Resonant | 3669870 | `PROTON_ENABLE_WAYLAND=1 PROTON_ENABLE_HDR=1 %command%` | default |
| Warframe | 230410 | none | Proton 9.0 |

GE-Proton comes from nixpkgs (`programs.steam.extraCompatPackages` in
`modules/gaming.nix`) and updates with the flake. Add `PROTON_LOG=1` to a game's
launch options only while debugging: it writes a `steam-<appid>.log` of hundreds
of MB to the home folder.

## Warframe

Key bindings and graphics settings live in `EE.cfg` inside the Proton prefix.
`warframe/EE.cfg` is a copy, kept in sync with `scripts/warframe-cfg`:

```bash
scripts/warframe-cfg save      # game → repo, then commit
scripts/warframe-cfg restore   # repo → game (launch Warframe once first on a new install)
```

Run either with Warframe closed.
