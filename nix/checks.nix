{
  pkgs,
  package,
}: {
  # Exercise the installed native hub, its CBOR version announcement, public
  # landing page, and credential-protected JSON API after cookie pairing.
  runtime =
    pkgs.runCommand "backplane-runtime-${package.version}" {
      nativeBuildInputs = [(pkgs.python3.withPackages (p: [p.cbor2]))];
    } ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      python3 ${./smoke.py} ${package} ${package.version}
      touch "$out"
    '';
}
