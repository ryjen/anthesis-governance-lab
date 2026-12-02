# Agent guidance

Follow the [shared engineering standards](https://github.com/hackelia-micrantha/.github/blob/main/docs/standards/README.md).

## Project-specific requirements

- Follow [scenario authoring](docs/scenarios/authoring.md) and [full verification](docs/runbooks/full-verification.md). Keep this lab an independent public consumer of the signed release; the deterministic verification suite must remain runnable without private Anthesis source, credentials, a live model or hosted services.
- Distinguish deterministic fixture and trial evidence from production runtime or governance guarantees.
