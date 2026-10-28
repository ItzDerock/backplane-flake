# Repackage upstream's Electron desktop and bundled Bun hub, not the classic release.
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
  serviceDir = "$out/libexec/backplane/runtime/resources/backplane-service";
in
  stdenv.mkDerivation {
    pname = "backplane";
    inherit (sources) version;

    src = fetchurl {
      inherit (platform) url hash;
    };
    sourceRoot = "backplane-${platform.dir}";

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
      mkdir -p "$out/libexec/backplane" "$out/bin" "$out/share/icons/hicolor/512x512/apps"
      cp -a runtime DESKTOP.json MANIFEST.json NOTICES.json PROVENANCE "$out/libexec/backplane/"
      install -m644 runtime/resources/app/backplane.png "$out/share/icons/hicolor/512x512/apps/backplane.png"
      runHook postInstall
    '';

    # gappsWrapperArgs is populated during fixup. Create wrappers afterwards,
    # and keep Chromium's dlopen libraries out of the embedded Bun hub's ELF.
    postFixup = ''

      # Keep Chromium's sandbox enabled. The Nix store cannot carry setuid
      # helpers; use unprivileged user namespaces instead of --no-sandbox.
      makeWrapper "$out/libexec/backplane/runtime/backplane-desktop" "$out/bin/backplane" \
        --set BACKPLANE_NO_UPDATE 1 \
        --set-default BACKPLANE_SERVICE "$out/bin/backplane-serve" \
        --prefix PATH : ${lib.makeBinPath tools} \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [libglvnd fontconfig freetype]}:/run/opengl-driver/lib \
        --add-flags --disable-setuid-sandbox \
        "''${gappsWrapperArgs[@]}"

      makeWrapper "${serviceDir}/backplane-serve" "$out/bin/backplane-serve" \
        --set BACKPLANE_NO_UPDATE 1 \
        --prefix PATH : ${lib.makeBinPath tools} \
        --add-flags "--web ${serviceDir}/web"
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
