# SPDX-License-Identifier: MIT OR Apache-2.0
# package.nix — the build, kept separate from flake.nix so a consumer can `callPackage` it with
# their own pkgs rather than being forced through this flake's nixpkgs pin.
{
  lib,
  stdenv,
  rustPlatform,
  pkg-config,
  gtk4,
  gtk4-layer-shell,
  wrapGAppsHook4,
  clippy,
  rustfmt,
}:

let
  src = builtins.path {
    path = ./.;
    name = "nixlaunch-src";
    # Keep the store copy to the things that actually affect the build. Without this every
    # screenshot or scratch file in the working tree becomes part of the derivation's input hash,
    # and the package rebuilds because a note changed.
    filter =
      path: type:
      let
        base = baseNameOf path;
      in
      # The release profile travels as cargo config, passed explicitly by the
      # release builds below: it must be in the store copy even though
      # dot-dirs are otherwise excluded.
      base == ".cargo"
      || !(
        lib.hasPrefix "." base
        || builtins.elem base [
          "target"
          "result"
          "packaging"
          "experiments"
          "studies"
        ]
      );
  };

  # Absolute store path, not a relative one: cargo-auditable (the auditable
  # wrapper rustPlatform builds with) re-runs `cargo metadata` from each
  # crate's own directory (CARGO_MANIFEST_DIR, e.g. gtk/ for the GTK shell)
  # while forwarding our --config verbatim. A relative path only resolves
  # for the top-level invocation from the source root; the forwarded one
  # from a crate directory dies with "failed to parse value from --config
  # argument ... as a dotted key expression".
  releaseConfig = "${src}/.cargo/release-profile.toml";
in

rustPlatform.buildRustPackage {
  pname = "nixlaunch";
  version = "0.1.0";

  inherit src;

  cargoLock.lockFile = ./Cargo.lock;

  # Rule 2: no [profile.*] tables in manifests. The release tuning lives in
  # .cargo/release-profile.toml (kept in the store copy by the src filter
  # above) and is passed explicitly to every release-mode cargo invocation.
  cargoBuildFlags = [
    "--config"
    releaseConfig
  ];
  cargoTestFlags = [
    "--config"
    releaseConfig
  ];

  # pkg-config finds gtk4/gtk4-layer-shell at build time; wrapGAppsHook4 is what makes the RUNTIME
  # work -- a GTK4 program launched without GSETTINGS_SCHEMA_DIR and the icon/theme paths set
  # starts and then fails at the first icon lookup, which looks like a broken icon theme rather
  # than a packaging mistake.
  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook4
  ];
  nativeCheckInputs = [
    clippy
    rustfmt
  ];
  buildInputs = [
    gtk4
    gtk4-layer-shell
  ];

  # Keep style and linting in the SAME gate as the build. CI runs `nix flake check`; putting these
  # here means a green package has compiled, tested, formatted, and passed clippy rather than
  # relying on a separate workflow step that can drift away from the derivation developers use.
  postCheck = ''
    cargo fmt --all -- --check
    cargo clippy --workspace --all-targets --all-features --profile release \
      --config ${releaseConfig} \
      --target ${stdenv.targetPlatform.rust.rustcTargetSpec} --offline -- -D warnings
  '';

  # THE CAIRO RENDERER, BY DEFAULT.
  #
  # GTK4 picks its GSK renderer by probing the GPU, and on a machine with a working Vulkan driver it
  # picks Vulkan. For this program that is the wrong trade in both directions, measured on a
  # three-machine, 191-application inventory:
  #
  #   cairo    settles in 0.52-0.55s, ~560ms CPU, 10 Wayland frames -- every run
  #   vulkan   one run was still burning CPU at 4.6s and had emitted 80 frames when it was killed
  #
  # Vulkan never reaching idle is its own bug and is being chased separately, but the renderer
  # choice is not a workaround for it: a launcher draws boxes, labels and icons, and there is
  # nothing here for a GPU pipeline to do. Bringing one up costs device init, shader compilation and
  # a driver thread pool -- entirely on the path between the keystroke and the window, which is the
  # only latency this program is judged on.
  #
  # `--set-default`, so this is a default and not a decree: GSK_RENDERER in the environment still
  # wins, which is what makes it possible to reproduce the comparison above without rebuilding.
  preFixup = ''
    gappsWrapperArgs+=(--set-default GSK_RENDERER cairo)
  '';

  meta = {
    description = "A Wayland launcher whose layout is a matrix: machines across, folders down, appsets within";
    longDescription = ''
      Every other Wayland launcher is a search box over one list, so the only way it can express
      "which machine" or "which kind of thing" is by making you narrow a single flat set. A screen
      is two-dimensional. nixlaunch uses both axes: columns are machines, rows are folders, and a
      cell is that machine's applications in that folder, arranged as lines. A line is an appset --
      a group you start in one keystroke.

      It does not discover applications itself. Each machine carries a command that prints its
      inventory as JSON, so the launcher works against a local desktop, a remote host over SSH, or
      a script echoing fixed data in a test, without knowing the difference.
    '';
    homepage = "https://github.com/corbet-nix/nixlaunch";
    license = [
      lib.licenses.mit
      lib.licenses.asl20
    ];
    mainProgram = "nixlaunch";
    platforms = lib.platforms.linux;
  };
}
