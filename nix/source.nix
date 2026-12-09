# The single upstream release this flake packages. A version bump changes this
# file (tag, source hash, pnpm dependency hash) in one reviewable change;
# `scripts/update-hashes.sh` regenerates the fixed-output hashes and re-syncs
# the pins below that are copied from upstream's lockfiles.
#
# Renovate (renovate.json) rewrites `version` and `commit` together from the
# annotation below; .github/workflows/renovate-hashes.yml then runs
# `scripts/update-hashes.sh` on the PR branch. Keep `commit` within a few lines
# of `version`, or the Renovate match stops spanning both.
{ fetchFromGitHub }:
rec {
  # renovate: datasource=github-tags depName=omnigent-ai/omnigent versioning=pep440
  version = "0.25.0";
  tag = "v${version}";
  # Commit the tag points at. Injected into the build metadata instead of
  # running `git rev-parse` (there is no .git in the Nix sandbox).
  commit = "19841e21189790ff0b3608f6c4d9d3366e3be7ee";

  src = fetchFromGitHub {
    owner = "omnigent-ai";
    repo = "omnigent";
    inherit tag;
    hash = "sha256-ozxGut4B+y2DL+SglQlYVAQCnYWXiROL0/ZBoRuBBW8=";
  };

  # The exact pnpm upstream pins (`packageManager` in its package.json), fetched
  # from the npm registry. The pnpm used for `fetchPnpmDeps` shapes its output, so
  # taking whatever pnpm the consumer's nixpkgs ships would make the dependency
  # hash below depend on the consumer's nixpkgs revision.
  pnpm = {
    version = "11.15.1";
    hash = "sha256-J0YGKbEBEWBOf5iIJ1O1M5iYaCDCDgoGXzpKXp59tx8=";
  };

  # Dependency store for `web` + `web/electron`, from the upstream pnpm
  # lockfile. Shared by the web UI and desktop derivations.
  pnpmDepsHash = "sha256-oHTkzVtrPSzZkCfQHP9yNHDO1RlCaogBtcisz2+U1Qw=";

  # Source-pinned PyPI-only dependencies absent from nixpkgs.
  celPython = {
    version = "0.5.0";
    # sha256 of the py3-none-any wheel, from upstream's uv.lock.
    wheelSha256 = "d0f85008b89655c2bb18d797d2fa3f96f2ed80f4a3b43b0e8138c6646581e5f6";
  };

  # Rust extension, so one prebuilt abi3 wheel per system: filename tags and
  # sha256 from upstream's uv.lock.
  frizbee = {
    version = "0.13.0";
    wheels = {
      x86_64-linux = {
        python = "cp310";
        platform = "manylinux_2_17_x86_64.manylinux2014_x86_64";
        sha256 = "133e329efa57912434c4de0f935158ea69b6c02a2157d5d772b3f8bb45cead76";
      };
      aarch64-linux = {
        python = "cp310";
        platform = "manylinux_2_17_aarch64.manylinux2014_aarch64";
        sha256 = "403243e75690aec90b37116bb2e4270c241355ce4a4ef1303f592780df422356";
      };
      aarch64-darwin = {
        python = "cp310";
        platform = "macosx_11_0_arm64";
        sha256 = "f2d6325358902642855de5ddeecde150783f33940e97d62ac1b80b578f1ae9da";
      };
    };
  };

  # Version-sensitive Python dependencies pinned to the tagged release's
  # uv.lock (sdist sha256; versions and hashes re-synced by
  # `scripts/update-hashes.sh`). nixpkgs-unstable exceeds upstream's compatible
  # ranges for these (openai <2.45, mcp <2, websockets <15), so only these are
  # built from the locked releases instead of relaxing the constraints.
  # certifi is deliberately not pinned: upstream requires >=2026.10.19, which
  # current nixpkgs-unstable satisfies with its stock cached package.
  pythonPins = {
    openai = {
      version = "2.41.0";
      sdistName = "openai";
      sha256 = "db5c362acd6604b84f076abbefa66826ea4b46ecba2954ed866e6a149a1352c0";
    };
    openai-agents = {
      version = "0.13.6";
      sdistName = "openai_agents";
      sha256 = "de7b3add7933ae704a5ee6e531f650d8aabb3ebaa1631f458ba39684a5ed966e";
    };
    mcp = {
      version = "1.30.0";
      sdistName = "mcp";
      sha256 = "445414625fce5c295faa505bb11bacece661ab6f4028d57c935db57820b7a3e4";
    };
    websockets = {
      version = "14.2";
      sdistName = "websockets";
      sha256 = "5059ed9c54945efb321f097084b4c7e52c246f2c869815876a69d1efc4ad6eb5";
    };
  };
}
