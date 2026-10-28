{
  pkgs,
  package,
}: {
  # Exercise the packaged executable, its embedded program, and installed web
  # assets. --version is not a supported Backplane CLI contract.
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
