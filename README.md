# Backplane for Nix

Nix packaging for [Backplane](https://github.com/BackplaneWorks/Backplane)'s official desktop and headless hub releases. Supports `x86_64-linux` and `aarch64-linux`.

## Run

With Nix flakes enabled:

```sh
# Desktop
nix run github:ItzDerock/backplane-flake

# Headless hub at http://127.0.0.1:3787
nix run github:ItzDerock/backplane-flake#serve -- --foreground --no-tailscale --host 127.0.0.1 --port 3787

# Install for your user
nix profile add github:ItzDerock/backplane-flake#backplane
```

## Use in your flake

Add an input:

```nix
inputs.backplane = {
  url = "github:ItzDerock/backplane-flake";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

Install `backplane.packages.${pkgs.stdenv.hostPlatform.system}.backplane`, or use `backplane.overlays.default` to expose `pkgs.backplane`.

For a NixOS headless service, add these entries to your `nixosSystem` modules list, with `backplane` in scope:

```nix
backplane.nixosModules.default
{
  services.backplane.enable = true;
}
```

The service listens on `127.0.0.1:3787`, runs as `backplane`, and stores state in `/var/lib/backplane`. See [module options](nix/module.nix) for extra packages, environment files, and Tailscale support. Keep the hub private; treat pairing tokens as credentials.

## Notes

- This repackages upstream binaries; it does not build Backplane from source. Updates are managed through Nix, not the app's self-updater.
- Install agent CLIs and CAD tools separately and make them available on `PATH`.
- Closing the desktop leaves its hub running. Stop it before switching versions. The desktop uses `~/.backplane-bend`; set an absolute `BACKPLANE_HOME` to change it.
- The desktop requires unprivileged user namespaces for Chromium's sandbox. Non-NixOS systems may also need [nixGL](https://github.com/nix-community/nixGL) for graphics.

## Development

From a local checkout:

```sh
python3 nix/update.py   # update to the latest stable upstream release
nix build
nix flake check
```
