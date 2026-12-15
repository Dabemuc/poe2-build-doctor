# PoE2 Build Doctor – MVP plan

Dec 15, 2026 @Daniel

## Goal and scope

The MVP lets a player paste a Path of Building code, or a pobb.in or poe.ninja link, and see how much each damage layer contributes and which layer is starved. All damage math runs in the browser on an unmodified Path of Building PoE2 (PoB2) engine compiled to WebAssembly. Cloudflare Workers only serves the app and fetches shared build links. Account login waits until GGG accepts new OAuth applications again.

**In scope**

- Build input: paste a PoB code, or a pobb.in or poe.ninja character link
- Damage stack for the character's main skill: one factor per layer
- Bottleneck detection: which layer gains the most from a standard test bump
- Static, general advice per layer ("how to get more penetration")
- One fixed, visible calculation config with a boss / map-mob toggle

**Out of scope for the MVP**

- Build-specific item or passive recommendations
- Defence analysis, ailment/DoT deep-dives, minion builds (shown only if PoB handles them out of the box)
- Saved history, accounts on our side, sharing links
- PoE2 account login and character import (GGG isn't accepting new OAuth applications; see Risks)

## Architecture

```mermaid
flowchart LR
  subgraph Browser
    Vue["Vue app<br/>Paste PoB code or link, report"]
    Engine["Engine Web Worker<br/>Unmodified PoB2 Lua in WASM"]
  end
  subgraph Cloudflare
    Worker["Cloudflare Worker<br/>Fetches shared build links, no login, no stored data"]
    Assets["Static assets<br/>Vue bundle, lua.wasm.gz, pob.bundle.gz"]
  end
  Sites["Build sites<br/>pobb.in, poe.ninja"]
  Vue <-- postMessage --> Engine
  Vue <-- HTTPS --> Worker
  Worker <-- HTTPS --> Sites
  Assets -- engine .gz --> Engine
```

The browser downloads the engine once and does all the math. The Worker only fetches shared build links, so it stays small and cheap.

## PoB WASM build pipeline

PoB2 stays an unmodified git submodule, and one CI script turns it into two compressed static assets: the Lua runtime (.wasm) and a bundle of PoB's Lua sources and data. These go out as static assets with the Worker deploy, not inside the Worker script, because the script limit is 10 MB compressed.

1. **Submodule:** `vendor/PathOfBuilding-PoE2`, pinned to a release tag. A PoE2 patch means bumping the tag, rebuilding, and redeploying.
2. **Runtime:** compile a plain Lua interpreter to WASM with Emscripten. LuaJIT can't target WASM. Add the native modules PoB expects (bit ops, utf8, zlib inflate for PoB codes) as small C or Lua shims.
3. **Headless entry:** `engine/bridge.lua` is our fork of PoB's `HeadlessWrapper.lua`. It stubs the SimpleGraphic calls and exposes `loadBuild(code)`, `setConfig(cfg)`, `calc()` and `probe(mod)`.
4. **Bundle:** pack `src/` (Modules, Classes, Data, TreeData) plus `bridge.lua` into one archive. Strip what headless mode never loads (images, fonts, UI). Expect roughly 34 MB raw and 4 MB gzipped, per the pob.awx.at reference project.
5. **Compress:** gzip both files with a content hash in the name (`pob-<hash>.bundle.gz`, `lua-<hash>.wasm.gz`). In the browser, unpack with `DecompressionStream('gzip')` into Emscripten's in-memory filesystem. This avoids depending on Cloudflare's Content-Encoding handling.
6. **Ship:** Vite builds the Vue app into `dist/`. The two engine files are copied into `dist/engine/`, and `wrangler deploy` uploads `dist/` as Workers static assets. Hashed names allow immutable cache headers.
7. **Smoke test in CI:** run the same WASM in Node against 3–5 fixture characters. Fail the build if DPS drifts beyond a tolerance from a native PoB run of the same commit.

## Backend: Cloudflare Worker

One Worker (TypeScript, Hono router) serves the app and fetches shared build links server-side, because the browser can't call pobb.in or poe.ninja directly (CORS). It never runs PoB and stores no user data.

| Route | Purpose |
| --- | --- |
| `GET /*` | Static assets: the Vue app and engine files from `dist/` |
| `GET /api/build?url=…` | Fetch a pobb.in or poe.ninja link and return the PoB code |

- **Allowlist:** only pobb.in and poe.ninja hosts, so the Worker can't be used as an open proxy.
- **Caching:** Cache API keyed by URL. pobb.in pastes don't change and can be cached for long; poe.ninja characters for a few minutes.
- **Etiquette:** identifiable User-Agent, respect rate limits, and check both sites' terms before launch.
- **Later (M5):** once GGG reopens OAuth registration, add `/auth/login`, `/auth/callback`, `/auth/logout` and the character routes, with tokens in KV and the client secret as a Worker secret.
- **Compliance:** the third-party notice in the footer; no GGG branding.

## Frontend: Vue app

Vue 3 + Vite + TypeScript with two screens: Input (paste a PoB code or link) and Report. The PoB engine lives in a Web Worker so the UI never freezes during calculations.

- **Engine worker (`engine.worker.ts`):** fetches and caches the engine files (Cache Storage, keyed by hash), boots the WASM, and answers typed messages: `init`, `loadBuild`, `calc`, `probe`. Use Comlink to keep the calls typed.
- **Engine boot early:** start downloading and initialising the engine on the Input screen so it's warm by the time a build is pasted.
- **State:** Pinia stores for `build` and `analysis`.
- **Report view:** a layer bar showing each factor (×4.1 increased, ×2.3 more, ×0.75 enemy resistance), a ranked list of marginal gains, and an advice card per weak layer. Charts with a light library such as ECharts or plain SVG.
- **Config panel:** enemy preset (boss / map mob), the main skill picker (from PoB's socket groups), and a short list of the assumptions PoB used.
- **Honesty:** list any modifiers PoB couldn't parse (its "red" mods) so users know what the numbers ignore.

## Analysis engine

The analysis has three steps on top of PoB's own output. Step 1 reads it, step 2 asks PoB a few what-if questions, and step 3 is plain content.

**1. Layer breakdown.** Read the main skill's results from PoB's output and breakdown tables and turn them into one factor per layer:

| Layer | Factor shown |
| --- | --- |
| Base + added damage | Average hit before modifiers |
| Conversion / gain as extra | Multiplier vs. unconverted base |
| Increased | 1 + sum of increased |
| More | Product of all more multipliers |
| Speed | Attacks or casts per second |
| Crit | Effective multiplier from chance × bonus |
| Hit chance | Accuracy vs. evasion (attacks only) |
| Enemy mitigation | Resistance after penetration and exposure |
| Damage taken | Debuffs such as shock or curses |

**2. Bottleneck detection (main feature).** For each layer, add one standard test modifier as a PoB custom modifier, recalculate, and record the percentage DPS change. Each probe is one recalculation in the browser, so about 10 probes per analysis is cheap.

| Probe | Test modifier |
| --- | --- |
| Increased | +10% increased damage |
| More | 10% more damage |
| Speed | +10% attack/cast speed |
| Crit chance | +5% crit chance |
| Crit bonus | +20% crit damage bonus |
| Penetration | +10% penetration of the main element |
| Accuracy | +100 accuracy |

The probe values are deliberately not of equal "cost". The report ranks layers by gain and flags outliers, for example: "+10% increased adds 2.4%, +10% penetration adds 14%".

**3. Advice.** A versioned JSON/Markdown file with one entry per layer: what it is, a trigger ("penetration probe > 2× the median probe"), and general sources for scaling that layer. No build-specific suggestions.

## Milestones

The riskiest part, PoB running in WASM, comes first. Each milestone ends with a concrete check.

1. **M0 – Engine spike.** Lua runtime in WASM, headless PoB boots in Node and computes DPS for one PoB code. *Done when:* the number matches native PoB.
2. **M1 – Engine in the browser.** Pipeline to `.gz` assets, Web Worker boot, and fixture characters in a bare Vue page. *Done when:* cold start under about 10 s, recalculation under about 300 ms on a mid-range laptop.
3. **M2 – Build input.** PoB code paste, the Worker fetch route for pobb.in and poe.ninja links, input validation and error messages. *Done when:* a PoB code, a pobb.in link and a poe.ninja link of my own characters all calculate.
4. **M3 – Analysis.** Layer breakdown, Bottleneck detection, advice content v1. *Done when:* the report for 5 different archetypes (attack, spell, crit, non-crit, totem) reads correctly.
5. **M4 – Polish + launch.** Report UI, config panel, unsupported-mod list, error states, the third-party notice. Soft launch on Reddit or the PoE forums to collect feedback.
6. **M5 – Account login (later).** Once GGG reopens OAuth registration: apply, then add the auth routes, KV sessions and direct character import. *Done when:* a player can log in and pick a character instead of pasting a code.

## Risks and open questions

| Risk | Mitigation |
| --- | --- |
| GGG isn't accepting new OAuth applications, so account login can't be built yet | PoB code and link input for the MVP; check the developer docs page regularly and apply when it reopens (M5) |
| Link fetches all come from Cloudflare IPs, so pobb.in or poe.ninja may rate-limit or object | Check their terms, identifiable User-Agent, cache aggressively; code paste always works as a fallback |
| Lua-in-WASM is slower than LuaJIT | Measure in M1. A single-build recalculation should be fine; probes can run lazily |
| PoB's config assumptions dominate the numbers | One fixed preset, shown openly, with a boss / map-mob toggle |
| PoE2 patches change mechanics and PoB data | Pin the submodule tag, rebuild on each PoB release, label the report with the PoB version |
| Probe sizes aren't comparable in cost | Present as "sensitivity", not "best upgrade"; refine weights later |

**Open questions**

- How does poe.ninja expose a character's PoB code (an export endpoint or the page's data), and do its terms allow fetching it?
- Check the license of krauthaufen/pob-web (pob.awx.at) before reusing any of its glue code. PoB itself is MIT.
- Is a static asset over a few MB acceptable on mobile, or does the MVP target desktop only?
