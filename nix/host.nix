# `omnigent` plus the programs native harnesses expect on PATH. Installing it
# starts nothing: a host executes agent work and must be started explicitly.
{
  lib,
  stdenv,
  callPackage,
  omnigent,
  tmux,
  bubblewrap,
  git,
  codex,
  # Harness executables Nix provides (omnigent's npm-based harness installer is
  # never used). Override to select others: `claude-code`, `opencode`, `goose-cli`.
  harnessPackages ? [ codex ],
  # Additional tools for a consumer's own harnesses or toolchains.
  extraPackages ? [ ],
}:
let
  hostTools = [
    tmux
    git
    # The runner lists, searches and stats workspace files by running
    # stdlib-only scripts as `python3 -I -c ...` in the session environment,
    # found on PATH. Without one every runner-served file-panel request fails
    # and the web UI shows "No files in workspace". This is the bare
    # interpreter behind Omnigent's env: stdlib only, already in the closure,
    # and it exposes none of Omnigent's site-packages to agents.
    omnigent.passthru.pythonEnv.python
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ bubblewrap ]
  ++ harnessPackages
  ++ extraPackages;
in
callPackage ./launchers.nix { } {
  pname = "omnigent-host";
  inherit (omnigent) version;
  inherit (omnigent.passthru) pythonEnv;
  pathPackages = hostTools;
  passthru = {
    inherit omnigent hostTools;
  };
  meta = omnigent.meta // {
    description = "Omnigent CLI with host dependencies (tmux, bubblewrap, harness CLIs)";
  };
}
