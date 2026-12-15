# PoE2 Build Doctor

Import a Path of Building 2 code or a public pobb.in share to compare your main skill’s damage layers. The browser runs Path of Building in a Web Worker. The Cloudflare Worker resolves pobb.in shares and serves the production build.

## Run locally

Use Node.js 22.12 or later and the system `patch` command.

```sh
git submodule update --init --recursive
npm ci
npm run dev
```

Open the Vite URL and try the Fireball example or paste a PoB2 code. To test link imports with the Cloudflare Worker, use the production build locally.

```sh
npm run build
npm run preview
```

For poe.ninja, use the character page’s **Import Code for Path of Building**. Its [API policy](https://poe.ninja/docs/api#what-is-not-allowed) reserves character and Path of Building endpoints for its own site. Account login is deferred while [GGG OAuth registration](https://www.pathofexile.com/developer/docs#getting-started) is closed.

## Verify and deploy

```sh
npm run check
npm run build
npm run engine:smoke
npx wrangler deploy --dry-run
```

The smoke check loads five build codes and compares hit DPS against recorded native PoB2 output at a 0.01% tolerance. CI also recomputes the reference values with native LuaJIT. To use a local reference interpreter, set `POB_NATIVE` to its absolute path and make `lua-utf8` available through `LUA_CPATH`.

Set `BUILD_FETCH_CONTACT` in the Worker environment to identify your deployment in outbound requests to pobb.in. With a configured Cloudflare account, deploy the checked build using `npx wrangler deploy`.

## Calculation scope

The standard boss and map mob presets start from PoB’s defaults and clear imported manual configuration, custom modifiers, and party buffs. PoB calculates the selected socket group’s direct hit DPS under those conditions. The report weights multiplicative layers across damage types. Situational effects, multiple entities and complex skills can make those layer factors approximate. Each sensitivity test adds one modifier to the preset and recalculates through PoB. The displayed gains measure sensitivity to the stated test sizes.

The release-tagged PoB2 submodule is the native reference. The asset build packages it with Wasmoon’s Emscripten Lua 5.4 runtime and translates the LuaJIT-specific syntax in the generated copy using [the compatibility patch](engine/lua54-syntax.patch). Browser shims cover the host APIs needed for headless calculation. PoB warms its catalogue in the background. Builds with unique or relic items wait for the catalogue so PoB can resolve their variant data. When upgrading PoB2, update the submodule, review the syntax patch, and verify fixture results against the new native release.
