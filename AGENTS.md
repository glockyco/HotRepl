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

Common local checks:

```bash
dotnet build src/HotRepl.Core/ --nologo -v q
dotnet test tests/HotRepl.Tests/ --nologo -v q
bun run test
bun run typecheck
bun run schemas:export
dprint check
typos
actionlint
```

Use the pinned repository gate:

```bash
nix run .#check
```

`pre-commit` auto-fixes staged C#, TypeScript, and documentation formatting. `nix run .#check` runs
the complete pre-push gate in the same environment as CI.

`--force` is required when no commits are ahead of `origin/HEAD` (e.g., a fresh checkout on `main`,
or manually validating before pushing). Without it, lefthook 2.x silently skips every command with
"no matching push files" and the gate passes vacuously. `git push` itself triggers the hook with
push refs and does not need `--force`.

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

## Verification expectations

- Run the narrowest command that covers the change before yielding.
- For C# behavior, prefer xUnit coverage under `tests/HotRepl.Tests/`.
- For protocol, SDK, CLI, MCP, and conformance behavior, update package tests under
  `packages/*/test`.
- Before claiming branch-level completion, run `nix run .#check`.

## Authoring Typed Commands

Use [`docs/authoring-commands.md`](docs/authoring-commands.md) when adding or changing typed control
commands. The canonical sample catalog is `src/HotRepl.UnityCommands/Commands/`, packaged by
`src/HotRepl.UnityCommands.BepInEx`, `src/HotRepl.UnityCommands.MelonLoader`, and the integrated
`src/HotRepl.Host.Lunaris` entry point; update those samples when the command-authoring API changes.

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
- Addressed responses go only to the originating connection; never fall back to a replacement
  client.
- Artifacts are references (`uri`, `path`, `sha256`, `byteSize`, `finalized`), not bulk payloads.
- BepInEx ships `HotRepl.Core.dll` and Core dependencies side-by-side; do not ILRepack/internalize
  Core, Fleck, or Newtonsoft.Json into `HotRepl.BepInEx.dll`.
- Lunaris ships only the copy-ready `bin/<Configuration>/netstandard2.1/plugins/HotRepl/` directory.
  Never ship Roslyn/BCL facades or loader-provided Newtonsoft.Json, Harmony, Unity, or Lunaris DLLs:
  Lunaris eagerly loads non-plugin DLLs as permanent libraries. OnDestroy must remove registrations,
  static host references, and logging hooks as well as disposing the engine.
- Evaluator timeout is capability-driven. `HardAbort` may abort the main thread; `Cooperative`
  cannot preempt every runtime loop.
- Mono.CSharp evaluates submitted code as C# 7.x. Do not raise this without replacing the evaluator.
- Do not update `mcs.dll` without running the full smoke test suite against a running game.

## Domain Constraints Agents Often Get Wrong

- **`varName * expr` is a parser bug in mcs.dll**: when `varName` was defined in a prior eval,
  Mono's interactive parser reads `varName * 2` as a pointer-type declaration. Use `2 * varName`.
  This is a mcs.dll limitation — do not attempt to fix it in HotRepl.
- **`Thread.Abort` and tight loops**: Mono does not inject safepoints at loop back-edges. A
  `while(true){}` eval may not abort on timeout. This is a Mono runtime limitation — document it, do
  not work around it in HotRepl.
- **Type memory leak**: class/struct/enum definitions loaded via persistent eval sessions may not be
  reclaimed until process exit. `reset` recreates the evaluator state but is not a full assembly
  unload boundary; use `Roslyn.Isolated` for stateless .NET 6 audit snippets.
- **Single client**: only one WebSocket connection is active at a time. A new connection replaces
  the prior session. Requests that session left queued are dropped, except its job cancellations,
  and its subscriptions stop. An eval it already started finishes without a recipient.

## Adding Protocol Messages

1. Add a `MessageType` const in `src/HotRepl.Protocol/MessageType.cs`.
2. Add the inbound or outbound C# record in `src/HotRepl.Protocol/Messages/Inbound/` or
   `Messages/Outbound/` (one public type per file; CI's MA0048 enforces this).
3. Add or update TypeScript types and schemas in `packages/protocol/src/`.
4. Handle the inbound type in `src/HotRepl.Core/Server/MessageRouter.cs`.
5. Add an `IEngineCommand` implementation if the message needs main-thread dispatch.
6. Add the `eval_result` / `eval_error` / `*_result` response in `ReplEngine.cs`.
7. Add xUnit and/or package test coverage.

## Code Conventions

- `HotRepl.Core` targets `netstandard2.0` and `netstandard2.1`; host adapters target their loader
  runtime. Keep Core free of loader-specific dependencies.
- Newtonsoft.Json for C# protocol serialization. Do not add a second C# JSON library.
- Fleck for WebSocket. Do not add a second WebSocket library.
- Bun workspaces own the TypeScript SDK, CLI, MCP, testing, and conformance packages. `HotRepl.Sdk`
  and `HotRepl.Testing` under `src/` are the first-party C# SDK and test harness; they pack to NuGet
  (`<IsPackable>true</IsPackable>`) but are not yet published.
- XML doc comments on all public symbols in `IReplHost.cs`, `ReplEngine.cs`, `ReplConfig.cs`.
- CSharpier formats every `.cs` file. CSharpier.MsBuild fails the build on unformatted code; the
  `pre-commit` hook auto-fixes staged C# before each commit.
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

When you ship a PR that changes any publishable package, add a changeset:

```bash
bun changeset
```

Pick the affected package(s) and a bump type (`patch` / `minor` / `major`). Write the summary for
the consumer, not the diff — it becomes the `CHANGELOG.md` entry and the GitHub Release body.

`updateInternalDependencies: "patch"` is configured, so internal dependents auto-bump as patches.
Listing only the directly-changed package is enough.

The workflow opens a `chore(release): version packages` PR on push to `main`. Merging that PR
publishes via npm trusted publishing (OIDC, no token) and creates one tagged GitHub Release per
published package. The workflow authenticates release branch pushes and PR operations with the
dependency updater GitHub App so GitHub runs CI for the release PR.

## Website

`site/` is the website at https://hotrepl.glockyco.com. It deploys by hand, with
`CLOUDFLARE_API_TOKEN` set:

```bash
bun run --cwd site build
bun run --cwd site cf-deploy
```

Afterwards, load `/` and `/protocol` in a browser.

## Shell Conventions

Always use non-interactive flags to avoid hanging:

```bash
cp -f src dst
mv -f src dst
rm -f file
rm -rf directory
dotnet build --nologo -v q
```
