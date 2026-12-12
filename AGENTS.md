# Agent Instructions

HotRepl: runtime C# REPL and typed command bridge over WebSocket for Unity games through
BepInEx/Mono, Lunaris/Mono, or MelonLoader/IL2CPP. This file is for agents working **on** this repo.
For agents using HotRepl to inspect a running game, see `.claude/skills/hotrepl/SKILL.md`.

## Commands

Work in the primary checkout. Enter the pinned environment automatically with nix-direnv or
explicitly with `nix develop`. Restore repository-owned mutable dependencies when they are absent:

```bash
dotnet tool restore
bun install --frozen-lockfile
lefthook install
```

The flake supplies .NET 10, the Bun version in `package.json`'s `packageManager`, formatters,
linters, and Lefthook on Darwin and Linux. Do not install a second Homebrew or user-level toolchain
for this repository. Run `nix run .#doctor` to report the pinned tools and optional local
assemblies. BepInEx host builds require `lib/`, `src/HotRepl.BepInEx/lib/`, and `Local.props`; Core
and package work does not.

Run the affected C# project or TypeScript package check without asking. These additional checks
cover schema, documentation and workflow changes:

```bash
bun run schemas:export
dprint check
typos
actionlint
```

For branch acceptance, run `nix run .#check`. It runs the pinned pre-push gate used by CI, even when
no refs are ahead. `lefthook.yml` defines the staged formatting and check hooks.

## Targeted checks

### C# projects

```bash
dotnet build src/HotRepl.Core/ --nologo -v q
dotnet build src/HotRepl.BepInEx/ --nologo -v q     # requires Unity DLLs in lib/
dotnet build src/HotRepl.Host.MelonLoader/HotRepl.Host.MelonLoader.csproj \
  -p:MelonLoaderPath="/path/to/Game/MelonLoader" \
  -p:Il2CppAssembliesPath="/path/to/Game/MelonLoader/Il2CppAssemblies"
dotnet build src/HotRepl.Host.Lunaris/HotRepl.Host.Lunaris.csproj --nologo -v q \
  -p:LunarisPath="/path/to/Lunaris.dll"
dotnet test tests/HotRepl.Tests/ --nologo -v q
dotnet test tests/HotRepl.Sdk.Tests/ --nologo -v q
dotnet test tests/HotRepl.Testing.Tests/ --nologo -v q
dotnet pack src/HotRepl.Sdk/ --nologo -v q -o /tmp/hotrepl-sdk-pack
dotnet pack src/HotRepl.Testing/ --nologo -v q -o /tmp/hotrepl-testing-pack
```

`TreatWarningsAsErrors=true` is unconditional. CSharpier.MsBuild runs during every build, so
unformatted C# fails `dotnet build`.

### TypeScript packages

Windows package development uses the Bun version declared in `package.json`, since the Nix
development shell supports Darwin and Linux. Run `bun run test` and `bun run typecheck` for the
package gate on Windows.

```bash
bun test packages/protocol/test
bun test packages/sdk/test packages/testing/test packages/conformance/test
bun test packages/cli/test
bun test packages/mcp/test
bun run --cwd packages/sdk typecheck
bun run --cwd packages/conformance typecheck
bun run --cwd packages/cli typecheck
bun run --cwd packages/mcp typecheck
```

Protocol/client behavior belongs in TypeScript package tests. Prefer `FakeRuntime` and `MockSession`
for deterministic SDK, CLI, MCP, and consumer-facade coverage.

For C# behavior, use the xUnit coverage under `tests/HotRepl.Tests/`.

## Authoring Typed Commands

Use [`docs/authoring-commands.md`](docs/authoring-commands.md) when adding or changing typed control
commands. The canonical sample catalog is `src/HotRepl.UnityCommands/Commands/`, packaged by
`src/HotRepl.UnityCommands.BepInEx`, `src/HotRepl.UnityCommands.MelonLoader`, and the integrated
`src/HotRepl.Host.Lunaris` entry point. Update those samples when the command-authoring API changes.

## Architecture Invariants

These are non-discoverable requirements; do not "simplify" them away:

- Fleck/WebSocket callbacks enqueue only. The main thread `Tick()` is the sole executor.
- Tick drain order is fixed: command queue, at most one control job start, at most one eval,
  subscription cancels, subscriptions. An eval cancel takes effect on the Fleck thread through that
  request's own token, so it is never cleared before the eval leaves the queue.
- `IReplHost` is the only platform boundary. Core must not import BepInEx, Lunaris, UnityEngine,
  MelonLoader, Il2CppInterop, game-specific types, `mcs.dll`, or Roslyn packages.
- Control handlers execute through the main-thread tick path, never directly from WebSocket
  callbacks.
- v2 has no auth/lease protocol. Loopback plus single-client replacement is the authority boundary.
- Send addressed responses only to the originating connection, never to a replacement client.
- Artifacts are references (`uri`, `path`, `sha256`, `byteSize`, `finalized`), not bulk payloads.
- BepInEx ships `HotRepl.Core.dll` and Core dependencies side-by-side. Do not ILRepack or
  internalize Core, Fleck, or Newtonsoft.Json into `HotRepl.BepInEx.dll`.
- Lunaris ships only the copy-ready `bin/<Configuration>/netstandard2.1/plugins/HotRepl/` directory.
  Never ship Roslyn/BCL facades or loader-provided Newtonsoft.Json, Harmony, Unity, or Lunaris DLLs:
  Lunaris eagerly loads non-plugin DLLs as permanent libraries. `OnDestroy` must remove
  registrations, static host references, and logging hooks as well as disposing the engine.
- Evaluator timeout is capability-driven. `HardAbort` may abort the main thread. `Cooperative`
  cannot preempt every runtime loop.
- Mono.CSharp evaluates submitted code as C# 7.x. Do not raise this without replacing the evaluator.
- Do not update `mcs.dll` without running the full smoke test suite against a running game.

Run live smokes in a test game only when the task covers them. Ask before writing to a game
installation or changing a live save. Claims about game behavior come from the running game or a
recording of the same build.

## Domain Constraints Agents Often Get Wrong

- For a variable defined in a prior eval, write `2 * varName` instead of `varName * 2`. The
  interactive parser in `mcs.dll` reads the latter as a pointer-type declaration.
- Mono does not inject safepoints at loop back-edges. A `while(true){}` eval may not abort on
  timeout. Document this runtime limit rather than working around it in HotRepl.
- Persistent eval types may stay in memory until process exit. `reset` recreates the evaluator
  without unloading assemblies. Use `Roslyn.Isolated` for stateless .NET 6 audit snippets.
- A new WebSocket client replaces the prior session. Its queued requests are dropped except for job
  cancellations, and its subscriptions stop. An eval it already started finishes without a
  recipient.

## Adding Protocol Messages

Follow [Changing the protocol](README.md#changing-the-protocol) for the C# and TypeScript message
contracts and their tests.

## Code Conventions

- `HotRepl.Core` targets `netstandard2.0` and `netstandard2.1`. Host adapters target their loader
  runtime.
- Newtonsoft.Json for C# protocol serialization. Do not add a second C# JSON library.
- Fleck for WebSocket. Do not add a second WebSocket library.
- Bun workspaces own the TypeScript SDK, CLI, MCP, testing, and conformance packages. The
  first-party C# packages `HotRepl.Sdk` and `HotRepl.Testing` pack to NuGet but are not published.
- XML doc comments on all public symbols in `IReplHost.cs`, `ReplEngine.cs`, `ReplConfig.cs`.
- No broad suppression baselines. Use targeted `[SuppressMessage]` with justification when a
  suppression is semantically required.

## Commits

Use `skill://commit-policy`. `commitlint.config.js` is the repository authority for the permitted
Conventional Commit types and subject constraints. The `commit-msg` hook enforces it.

## Releases

The four publishable npm packages (`@hotrepl/protocol`, `@hotrepl/sdk`, `@hotrepl/cli`,
`@hotrepl/mcp`) are released by `.github/workflows/release.yml` driven by
[changesets](https://github.com/changesets/changesets). `@hotrepl/testing` and
`@hotrepl/conformance` are workspace-internal (`"private": true`) and never publish.

Add a changeset for a PR that changes any publishable package:

```bash
bun changeset
```

Pick the affected package(s) and a bump type (`patch` / `minor` / `major`). Write the summary for
the consumer. It becomes the `CHANGELOG.md` entry and the GitHub Release body.

`updateInternalDependencies: "patch"` is configured, so internal dependents auto-bump as patches.
Listing only the directly-changed package is enough.

Ask before pushing, dispatching the release workflow, or merging the release PR. On push to `main`,
the workflow opens or updates the `chore(release): version packages` PR using the dependency updater
GitHub App so CI runs. Merging that PR triggers npm trusted publishing (OIDC, no token) and creates
one tagged GitHub Release per published package. Manual dispatch also runs this workflow.

## Website

Build the website at `site/` locally without asking. Ask before `cf-deploy`, which publishes to
https://hotrepl.glockyco.com. Set `CLOUDFLARE_API_TOKEN` for an approved deploy:

```bash
bun run --cwd site build
bun run --cwd site cf-deploy
```

Afterwards, load `/` and `/protocol` in a browser.
