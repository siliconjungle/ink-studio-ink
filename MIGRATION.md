# Running the Studio port

This tree starts with the existing Ink Studio renderer, sculpting and pixel editor. The compatibility package adds the current Studio API from `shapeshift-labs-ink-studio` at `ee23e527e767bd90a47edc8a817c6774dbfd7a83`.

Use Node 22.14 or newer and the Ink compiler used for Inkwell. Set `INK` to the executable if it is outside PATH.

```sh
npm ci --ignore-scripts
npm run build
npm test
npm run audit:api
npm run compare:scalars
npm run compare:vectors
npm run compare:linked
npm run audit:priorities
```

After building, `require('.').load()` exposes the Studio toolkit with the migrated kernels installed. The original package remains available as `require('ink-studio')` for comparisons. Build output stays in `build/`. Run the older renderer's separate GPU build and tests as described in the README.

## What counts as a port

`npm run audit:api -- --json` reports callable paths, including aliases. A partial factory still relies on original behavior for one or more operations. Unregistered methods use the pinned package. A full path count is necessary for completion. It does not prove migration of closed-over helper calls, getter bodies, factory results or browser bundles. `node scripts/API.mjs --strict` fails until the registered surface is complete.

## Reproducing conversions

The scalar emitter adapts the MIT-licensed Ink Web scalar implementation at `752cdca8d6e539048b458508a8f48ec424bd0450`. The original license is in `scripts/raising/LICENSE`. The source generator checks the exact syntax and explicit types of reviewed callbacks and emits ordinary Ink. Run `node scripts/raising/kernels.mjs`, `node scripts/raising/geometry.mjs` and `node scripts/raising/linked.mjs` to regenerate the scalar, vector and linked modules. The test suite checks these against the pinned JS source.

Corpus comparisons discover candidate numeric signatures and compare independently compiled Ink against reference expressions on seeded input. They are development tools for trusted source. They do not change the compatibility API. Provide a local source directory as a positional argument to compare another corpus. Only reviewed signatures with API tests are installed. The JS ABI translates non-finite floating-point values to and from the compiler's tagged representation.

The linked pass follows local functions and immutable constants in lexical scope. Generated functions are checked against the reviewed paths in `web/studio-linked.mjs`. Ambiguous captures fail generation. Run `node scripts/raising/public.mjs` for additional public candidates and `npm run audit:priorities` to count the first unsupported operation in each routine. The API audit escapes a literal period within a name as `%2E`.
