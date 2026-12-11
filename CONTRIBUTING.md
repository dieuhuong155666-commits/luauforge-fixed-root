# Contributing to Prometheus

Thanks for contributing to Prometheus.

## Requirements

- Keep pull requests focused and small where possible.
- Follow the existing project style and structure.
- Ensure your changes do not break existing tests and behavior.
- Add or update tests when changing behavior.
- Document user-visible changes clearly.

## Running Tests

The Render API Dockerfile runs project validation, Lua 5.1 module checks,
Luau lowering/VM smoke tests, Anti-Tamper profile checks, generated-output
syntax checks, and REST routing tests during the image build. Run:

```bash
./scripts/run-tests.sh
./scripts/run-tests.sh --no-cache
./scripts/run-tests.sh --tag luauforge-api:local
```

The helper requires Docker. A successful build means the checks embedded in
the Dockerfile completed; Roblox Studio runtime compatibility and live Render
deployment still require target-environment tests.

## Reporting Bugs

When opening a bug report, include:

- Clear bug description
- Expected behavior
- Steps to reproduce
- A minimal reproducible example shared via the Prometheus Playground: https://prometheus-lua.github.io/Prometheus/
- Config used (preset/custom config)
- Produced output and relevant errors/logs
- Environment details (OS, Lua/LuaJIT version)

Bug reports without a reproducible minimal example may be closed until reproducible information is provided.

## Contributing New Steps / Features

If a new step or feature might break existing scripts:

- It must be clearly documented as potentially breaking.
- It must not be added to any default pipeline.
- It should only be available through custom configuration.

When proposing such a change, include migration guidance and examples for users.
