# Repackage upstream's native desktop, hub, helpers and embedded Chromium runtime.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  wrapGAppsHook3,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  fontconfig,
  freetype,
  glib,
  gtk3,
  libgbm,
  libglvnd,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxrandr,
  libxkbcommon,
  nspr,
  nss,
  pango,
  vulkan-loader,
  wayland,
  systemd,
  bash,
  coreutils,
  curl,
  findutils,
  gawk,
  git,
  gnugrep,
  gnused,
  gnutar,
  gzip,
  procps,
  xdg-utils,
  sources ? import ./sources.nix,
}: let
  platform = sources.platforms.${stdenv.hostPlatform.system}
    or (throw "Backplane has no packaged release for ${stdenv.hostPlatform.system}");
  # Upstream's shell-based integrations resolve these programs through PATH.
  tools = [bash coreutils curl findutils gawk git gnugrep gnused gnutar gzip procps systemd xdg-utils];
  runtimeDir = "$out/libexec/backplane";
in
  stdenv.mkDerivation {
    pname = "backplane";
    inherit (sources) version;

    src = fetchurl {
      inherit (platform) url hash;
    };
    # The archive has no enclosing directory. Keep build-environment files
    # outside the source tree copied into the installed runtime.
    unpackPhase = ''
      runHook preUnpack
      mkdir source
      tar -xzf "$src" -C source
      cd source
      runHook postUnpack
    '';

    nativeBuildInputs = [autoPatchelfHook makeWrapper copyDesktopItems wrapGAppsHook3];
    dontWrapGApps = true;
    buildInputs = [
      stdenv.cc.cc.lib
      alsa-lib
      at-spi2-atk
      at-spi2-core
      atk
      cairo
      cups
      dbus
      expat
      glib
      fontconfig
      freetype
      gtk3
      libgbm
      libx11
      libxcb
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxrandr
      libxkbcommon
      nspr
      nss
      pango
      systemd
      vulkan-loader
      wayland
    ];
    # Bun executables contain appended program data; stripping corrupts them.
    dontStrip = true;
    dontConfigure = true;
    dontBuild = true;

    desktopItems = [
      (makeDesktopItem {
        name = "backplane";
        desktopName = "Backplane";
        comment = "Agentic hardware development workspace";
        exec = "backplane %U";
        icon = "backplane";
        categories = ["Development" "Electronics"];
        startupWMClass = "Backplane";
      })
    ];

    installPhase = ''
      runHook preInstall
      mkdir -p "${runtimeDir}" "$out/bin" "$out/share/icons/hicolor/scalable/apps"
      cp -a . "${runtimeDir}/"
      install -m644 assets/icon/backplane-desktop.svg "$out/share/icons/hicolor/scalable/apps/backplane.svg"
      runHook postInstall
    '';

    # gappsWrapperArgs is populated during fixup. Keep desktop-only dlopen
    # libraries out of the hub's environment.
    postFixup = ''

      # Keep the native binaries beside their assets and CEF runtime. The
      # desktop starts this immutable hub directly, without upstream's updater.
      makeWrapper "${runtimeDir}/backplane-gpui" "$out/bin/backplane" \
        --set BACKPLANE_NO_UPDATE 1 \
        --set-default BACKPLANE_HUB_BIN "$out/bin/backplane-serve" \
        --prefix PATH : ${lib.makeBinPath tools} \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [libglvnd vulkan-loader wayland]}:/run/opengl-driver/lib \
        "''${gappsWrapperArgs[@]}"

      # Keep the headless entrypoint's defaults; explicit CLI arguments win.
      # Subprocess reaping and CAD rendering require their mode flag first.
      makeShellWrapper "${runtimeDir}/backplane-hub" "$out/bin/backplane-serve" \
        --set BACKPLANE_NO_UPDATE 1 \
        --prefix PATH : ${lib.makeBinPath tools} \
        --run 'case "''${1-}" in --render|--agent-reaper) ;; *) set -- --home "''${BACKPLANE_HOME:-$HOME/.backplane/hub}" --port "''${BACKPLANE_PORT:-3787}" "$@" ;; esac'
    '';

    passthru = {
      inherit sources;
    };

    meta = {
      description = "Agentic hardware development workspace with KiCad and FreeCAD viewers";
      homepage = "https://github.com/BackplaneWorks/Backplane";
      changelog = "https://github.com/BackplaneWorks/Backplane/releases/tag/v${sources.version}";
      license = lib.licenses.mit;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
      platforms = builtins.attrNames sources.platforms;
      mainProgram = "backplane";
    };
  }
