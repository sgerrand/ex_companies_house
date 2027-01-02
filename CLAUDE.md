# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Development

### Setup

```shell
bin/setup   # installs Homebrew tools and activates Lefthook pre-commit hooks
mix setup   # fetches Elixir dependencies
```

`bin/setup` requires [Homebrew](https://brew.sh) and installs: `actionlint`, `check-jsonschema`, `lefthook`, and `mado` (via the `akiomik/mado` tap).

### Commands

- Run all tests: `mix test`
- Run single test: `mix test path/to/test_file.exs:line_number`
- Run specific test file: `mix test path/to/test_file.exs`
- Lint: `mix credo`
- Check for retired packages and security advisories: `mix hex.audit` (fix with `mix deps.update <package>`)
- Format: `mix format`
- Test coverage: `mix coveralls`

### Pre-commit hooks (Lefthook)

Activated by `bin/setup`. Hooks run in parallel on staged files:

- `mix-format` — checks `*.{ex,exs}` are formatted
- `actionlint` — lints GitHub Actions workflow files
- `check-github-workflows` — validates workflow files against JSON schema
- `check-dependabot` — validates `.github/dependabot.yml` against JSON schema
- `check-release-please-config` — validates `release-please-config.json`
- `check-release-please-manifest` — validates `.release-please-manifest.json`
- `markdownlint` — runs `mado check` on staged `*.md` files (config in `mado.toml`)

### CI

`.github/workflows/ci.yml` runs on every pull request and on pushes to `main`.

- `Required` is the merge gate. The `main` ruleset requires it, along with `Report Mix Dependencies`. It runs with `if: always()` and fails if any job in its `needs` failed or was cancelled. Without that, a failed job would make `Required` skip, and GitHub counts a skipped required check as passing. Add every new job that should block merges to its `needs`.
- `Lint` runs `mix deps.get --check-locked`, `mix format --check-formatted`, `mix deps.unlock --check-unused`, `mix hex.audit` and `mix credo --strict`. Like `coverage`, `docs` and `dialyzer`, it gets its Elixir and OTP versions from `.tool-versions`. The test matrix only compiles code and runs tests. The lock check must stay first: a plain `mix deps.get` can rewrite an outdated `mix.lock`, and the check would then pass.
- The test matrix is a plain `include` list of Elixir/OTP pairs. To test a new Elixir or OTP version, add the pairs you want. There is no exclude list to update.
- The test matrix starts at OTP 26. OTP 25 no longer gets fixes, and Hex has no OTP 25 builds for the Ubuntu 26.04 runners that `ubuntu-latest` uses.
- Cache keys use the versions that were actually installed (`steps.setup-beam.outputs.otp-version` and `elixir-version`), not matrix values such as `1.20`. That way a new patch release starts with a fresh `_build`. Give the setup step `id: setup-beam` in any new job.

## Architecture

This is an Elixir HTTP client library for the [Companies House API](https://developer-specs.company-information.service.gov.uk/) (UK government company data). It is structured in layers:

```text
CompaniesHouse           ← Public API (20 functions: get_, list_, search_, stream_)
    ↓
CompaniesHouse.Client    ← Behaviour + struct (environment: :sandbox | :live)
    ↓
CompaniesHouse.Client.Req ← Req-based HTTP implementation
```

**`CompaniesHouse`** is the main facade. All public functions accept optional `params` and `client` keyword args, defaulting to `%Client{}` (sandbox environment).

**`CompaniesHouse.Client`** defines the HTTP behaviour (`get/2` and `get/3`) and the client struct. The concrete implementation is selected via application config (`config :companies_house, :http_client, ...`), which allows tests to swap in a Mox mock. The Companies House data API is read-only, so the behaviour exposes GET only — there are no POST/PUT/DELETE methods.

**`CompaniesHouse.Client.Req`** builds the Req request with Basic Auth (API key from config), routes to sandbox or live base URL, and normalises responses: 200–299 → `{:ok, body}`, others → `{:error, {status, body}}`.

**`CompaniesHouse.Config`** reads `:api_key`, `:environment`, and `:retry` from application config, raising `ConfigError` for missing or invalid values. `:retry` defaults to `false` and is passed straight through to `Req` (e.g. `:safe_transient` to honour `Retry-After` on `429`/`503`). The canonical list of valid environments lives in `Config.valid_environments/0`; `Client` reads it at compile time so the two cannot drift.

## Releases

Releases are cut by [release-please](https://github.com/googleapis/release-please) via the [release-mate/action](https://github.com/release-mate/action) reusable workflow (`.github/workflows/release-please.yml`). Release-mate mints a short-lived GitHub App installation token instead of a PAT, so the workflow requires two org/repo secrets:

- `RELEASE_MATE_CLIENT_ID` — Release Mate GitHub App Client ID
- `RELEASE_MATE_PRIVATE_KEY` — PEM-encoded private key for the same app

The legacy `RELEASE_PLEASE_PAT` secret is no longer used. Config/manifest paths default to `release-please-config.json` and `.release-please-manifest.json`.

## Testing

Tests use **Mox** for unit tests (mock the `Client` behaviour) and **`Req.Test`** for tests of `Client.Req`. `test/test_helper.exs` makes Req send every request to `Req.Test`, so no test reaches the network: set each expected request with `Req.Test.expect/2`. The mock is configured in `config/config.exs` for the test environment.

- Tests that mutate application env must use `async: false`.
- List endpoints extract the `items` key automatically; tests should reflect this.
- `CompaniesHouse.Response` is excluded from coverage (it's a type-only module).

## Conventions

- Environments: `:sandbox` (default, safe) and `:live`.
- Non-200 HTTP responses surface as `{:error, {status_code, body}}`; network/transport failures surface as `{:error, exception}`. Both shapes are captured by `Response.error()`.
- List endpoints return `{:ok, [item]}` by extracting `body["items"]`. They return only a **single page** and discard pagination metadata — `stream_*` is the way to fetch all pages. Document this on every `list_*` function.
- Search endpoints return `{:ok, map()}` with the full response envelope (pagination fields included alongside `"items"`).
- `stream_*` functions return `Enumerable.t()` (a lazy `Stream`), not `Response.t()`. They auto-paginate at 100 items per page and stop silently on API error. An empty `items` page is treated as terminal (guards against an infinite loop when `total_results` outruns the items actually returned).
- No Ecto—don't add it. Data is plain maps from JSON responses.
- All public functions have `@doc`, `@spec`, and doctests where applicable.
- The `CompaniesHouse` facade reaches the HTTP layer via `Client.get/2` and `Client.get/3` (the `defdelegate ... to: @impl_module` seam in `Client`). There is one indirection point — don't reintroduce a separate `compile_env(:http_client)` lookup in the facade.

At the end of every change, update CLAUDE.md with anything useful that would have been helpful at the start.
