# The shared runtime: the three lockstep Python distributions (omnigent,
# omnigent-client, omnigent-ui-sdk) installed as one application closure, with
# the prebuilt web UI, and with self-update disabled.
{
  lib,
  python3,
  stdenv,
  autoPatchelfHook,
  callPackage,
  upstream,
  webAssets,
  # Optional extras. `withKubernetes` is the server variant for the managed
  # Kubernetes sandbox provider (spec: "Managed-sandbox support").
  withKubernetes ? false,
}:
let
  py = python3.pkgs;

  # Build only the version-sensitive dependencies from upstream's lock. Keep
  # the rest of nixpkgs' Python package set untouched so its cached outputs
  # retain their original derivation hashes.
  pinned = lib.mapAttrs (
    name: _:
    py.${name}.overridePythonAttrs (
      o:
      let
        v = upstream.pythonPins.${name};
      in
      {
        inherit (v) version;
        src = py.fetchPypi {
          pname = v.sdistName;
          inherit (v) version sha256;
        };
        patches = [ ];
        doCheck = false;
      }
      // lib.optionalAttrs (name == "openai") {
        # nixpkgs' openai is a newer major (3.x) whose recipe no longer fits
        # the locked 2.x sdist, so declare 2.x's own: its postPatch relaxes a
        # different exact hatchling pin (and patches tests we don't run), its
        # build-system dropped hatch-fancy-pypi-readme, and its dependencies
        # swapped httpx for httpx2 and dropped distro/tqdm. The list below is
        # 2.41.0's pyproject `dependencies`. `--replace-fail` breaks loudly if
        # a pin bump changes the hatchling pin.
        postPatch = ''
          substituteInPlace pyproject.toml \
            --replace-fail '"hatchling==1.26.3"' '"hatchling"'
        '';
        build-system = [
          py.hatchling
          py.hatch-fancy-pypi-readme
        ];
        dependencies = with py; [
          anyio
          distro
          httpx
          jiter
          pydantic
          sniffio
          tqdm
          typing-extensions
        ];
      }
      // lib.optionalAttrs (name == "openai-agents") {
        # Newer nixpkgs openai-agents dropped types-requests, which the locked
        # 0.13.x still lists as a runtime dependency. Use the pinned versions
        # of its openai/mcp/websockets dependencies as well.
        dependencies = replacePinned (o.dependencies or [ ]) ++ [ py.types-requests ];
      }
      // lib.optionalAttrs (name == "mcp") {
        # 2.x split types into a separate package that 1.x does not have, and
        # 1.x needs two packages the 2.x set dropped.
        dependencies =
          replacePinned (lib.filter (d: (d.pname or "") != "mcp-types") (o.dependencies or [ ]))
          ++ [
            py.httpx-sse
            py.pydantic-settings
          ];
      }
    )
  ) upstream.pythonPins;

  # A stock package that enters this closure must not bring a second version
  # of a pinned module onto sys.path.
  replacePinned = map (d: if d ? pname && pinned ? ${d.pname} then pinned.${d.pname} else d);

  claude-agent-sdk = py.claude-agent-sdk.overridePythonAttrs (o: {
    dependencies = replacePinned (o.dependencies or [ ]);
  });

  # Not in nixpkgs. Pure Python; requires google-re2 (in nixpkgs), lark,
  # jmespath, pendulum, pyyaml. Installed from the pinned upstream wheel.
  cel-python = py.buildPythonPackage {
    pname = "cel-python";
    inherit (upstream.celPython) version;
    format = "wheel";
    src = py.fetchPypi {
      pname = "cel_python";
      inherit (upstream.celPython) version;
      format = "wheel";
      dist = "py3";
      python = "py3";
      sha256 = upstream.celPython.wheelSha256;
    };
    dependencies = with py; [
      google-re2
      jmespath
      lark
      pendulum
      pyyaml
    ];
    pythonImportsCheck = [ "celpy" ];
  };

  # Not in nixpkgs. Installed from the pinned upstream wheel for this system.
  frizbee =
    let
      wheel = upstream.frizbee.wheels.${stdenv.hostPlatform.system};
    in
    py.buildPythonPackage {
      pname = "frizbee";
      inherit (upstream.frizbee) version;
      format = "wheel";
      src = py.fetchPypi {
        pname = "frizbee";
        inherit (upstream.frizbee) version;
        inherit (wheel) python platform sha256;
        format = "wheel";
        dist = wheel.python;
        abi = "abi3";
      };
      nativeBuildInputs = lib.optional stdenv.hostPlatform.isLinux autoPatchelfHook;
      buildInputs = lib.optional stdenv.hostPlatform.isLinux stdenv.cc.cc.lib;
      pythonImportsCheck = [ "frizbee" ];
    };

  # Both SDK pyprojects cap `hatchling<1.32.0` because 1.32 writes core
  # metadata 2.5, which twine/PyPI do not accept yet. That only matters for
  # uploading; a Nix build never uploads, and nixpkgs ships hatchling 1.32, so
  # drop the cap. `--replace-fail` breaks the build once upstream removes it,
  # which is the cue to delete this.
  dropHatchlingCap = ''
    substituteInPlace pyproject.toml \
      --replace-fail '"hatchling>=1.27,<1.32.0"' '"hatchling>=1.27"'
  '';

  # `omnigent-client` and `omnigent-ui-sdk` are built from the same source
  # revision and installed alongside the main package. omnigent-client's
  # requirement on `omnigent==X` is a metadata-only back-edge of a cycle:
  # omnigent-client genuinely imports `omnigent.server.schemas` etc. at runtime,
  # so it is only valid inside this one closure (see `passthru.tests`).
  omnigent-client = py.buildPythonPackage {
    pname = "omnigent-client";
    inherit (upstream) version src;
    pyproject = true;
    sourceRoot = "${upstream.src.name}/sdks/python-client";
    postPatch = dropHatchlingCap;
    build-system = [ py.hatchling ];
    dependencies = with py; [
      httpx
      pydantic
    ];
    # Break the metadata cycle; omnigent comes from the same closure.
    pythonRemoveDeps = [ "omnigent" ];
    doCheck = false;
  };

  omnigent-ui-sdk = py.buildPythonPackage {
    pname = "omnigent-ui-sdk";
    inherit (upstream) version src;
    pyproject = true;
    sourceRoot = "${upstream.src.name}/sdks/ui";
    postPatch = dropHatchlingCap;
    build-system = [ py.hatchling ];
    dependencies =
      (with py; [
        rich
        prompt-toolkit
        pyyaml
      ])
      ++ [ omnigent-client ];
    doCheck = false;
  };
  omnigent-lib = py.buildPythonPackage {
    pname = "omnigent";
    inherit (upstream) version src;
    pyproject = true;

    patches = [ ./patches/nix-build-and-upgrade.patch ];

    build-system = [ py.setuptools ];

    # Current nixpkgs-unstable satisfies upstream's certifi>=2026.10.19 floor.
    # The flake's own lock is slightly older, so relax only omnigent's direct
    # metadata requirement instead of pinning certifi and changing the hashes
    # of its many reverse dependencies.
    #
    # python-dateutil is relaxed for the opposite reason: nixpkgs moved to 4.0
    # while upstream still declares `<3`. Omnigent only uses `dateutil.rrule`
    # (including the iterator internals in `_bounded_rrule.py`), which imports
    # and iterates correctly on 4.0. Drop this once upstream widens the bound.
    pythonRelaxDeps = [
      "certifi"
      "python-dateutil"
    ];

    # Phase split: the web UI is built offline by `webAssets`; the Python phase
    # must not try to run pnpm.
    env = {
      OMNIGENT_SKIP_WEB_UI = "true";
      OMNIGENT_BUILD_COMMIT_SHA = upstream.commit;
    };

    postPatch = ''
      mkdir -p omnigent/server/static
      cp -r ${webAssets}/web-ui omnigent/server/static/web-ui
      chmod -R u+w omnigent/server/static/web-ui
    '';

    dependencies =
      (with py; [
        pyyaml
        json5
        rich
        prompt-toolkit
        starlette
        uvicorn
        httpx
        ftfy
        psutil
        keyring
        pillow
        tomlkit
        alembic
        anyio
        cachetools
        filelock
        click
        fastapi
        pexpect
        pyte
        pydantic
        sqlalchemy
        zstandard
        tiktoken
        opentelemetry-api
        pyjwt
        argon2-cffi
        packaging
        certifi
        protobuf
        python-dateutil
        # PostgreSQL backend (the `postgres` extra): the production database.
        psycopg
      ])
      ++ (with pinned; [
        openai
        openai-agents
        mcp
        websockets
      ])
      ++ [ claude-agent-sdk ]
      ++ replacePinned py.uvicorn.optional-dependencies.standard
      ++ py.pyjwt.optional-dependencies.crypto
      ++ lib.optionals withKubernetes [ py.kubernetes ]
      ++ [
        cel-python
        frizbee
        omnigent-client
        omnigent-ui-sdk
      ];

    # The package's own pytest suite needs network, harness CLIs and a database;
    # behaviour is covered by `checks.*`.
    doCheck = false;

    pythonImportsCheck = [
      "agents"
      "mcp"
      "websockets"
      "omnigent"
      "omnigent.cli"
      "omnigent.server.app"
      "omnigent.host.mcp_tools"
      "omnigent.host.connect"
      "omnigent_client"
      "omnigent_ui_sdk"
    ];

    postInstall = ''
      # Docker-image entrypoint: the supported "external runners only" server
      # (no in-process harness execution; DATABASE_URL + config file driven).
      install -Dm644 deploy/docker/entrypoint.py $out/libexec/omnigent/server_entrypoint.py
    '';

    meta = {
      description = "Omnigent Python distributions (omnigent, omnigent-client, omnigent-ui-sdk)";
      license = lib.licenses.asl20;
    };
  };

  # `sys.executable` must be an interpreter that can import the closure:
  # omnigent re-spawns itself (`sys.executable -P -m omnigent.runner._entry`,
  # the daemons, `sys.executable -I` git helpers). A site-patched script wrapper
  # only fixes the first process, so run everything on one `withPackages`
  # interpreter instead.
  pythonEnv = python3.withPackages (_: [ omnigent-lib ]);
in
callPackage ./launchers.nix { } {
  pname = "omnigent";
  inherit (upstream) version;
  inherit pythonEnv;
  serverEntrypoint = "${omnigent-lib}/libexec/omnigent/server_entrypoint.py";
  passthru = {
    inherit
      webAssets
      cel-python
      omnigent-client
      omnigent-ui-sdk
      omnigent-lib
      pythonEnv
      ;
    # Fixed-output sources of the pinned dependencies, for hash-independence checks.
    pythonSources = lib.mapAttrs (_: p: p.src) pinned;
    # The pinned cel-python wheel (celPython in source.nix), likewise.
    celPythonSource = cel-python.src;
    # Likewise for this system's frizbee wheel.
    frizbeeSource = frizbee.src;
  };
  meta = {
    description = "Declarative agent authoring and runtime framework (server, CLI, host)";
    homepage = "https://github.com/omnigent-ai/omnigent";
    license = lib.licenses.asl20;
    mainProgram = "omnigent";
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
}
