# Ink Studio

Ink Studio is a library of Ink modules for building and rendering scenes. Import the source modules you use. The Ink compiler supplies executable targets and shader output.

[Inkwell Rebirth](https://github.com/siliconjungle/inkwell-ink) is the first consumer for the current rendering work. The priorities come from the calls made by Slate Crossing, including ground contact, painted surfaces, lighting and animated splats.

## Build and check

Use the [Ink compiler at ba55b8ed](https://github.com/siliconjungle/ink-lang/commit/ba55b8edcff48d1b769c4eda05fa9ad535efef8f). Set `INK` to the executable if it is outside your PATH.

```sh
scripts/check.sh
python3 scripts/check-library.py
scripts/build.sh --shaders
```

The check runs the source boundary, Ink tests and shader compilation. Run `scripts/check.sh --sources` to check the source boundary alone. Use a fresh output directory or set `OUT` for an isolated build. Native hosts expect artifacts in `build/`.

Several scene, material, lighting and sculpt preview tests compose enough transforms in a single call to exceed the default evaluation depth. The check script runs those suites with a larger test stack. To replay a scene test directly, use `ink test --deep-tests tests/render_stage_scene.test.ink`.

The [cellular sandbox](src/sandbox.ink) accepts a packed splat scene and a [grid specification](src/sand_grid.ink). Use `attach` before animation starts. Call `update` with time in seconds and clear dirty rows once uploaded. Local mode advances in place on the caller's tick. In worker mode, deliver each request to `serve` in order and pass returned packets to `receive`. The host owns the worker and timer. The [checkpoint and display tests](tests/sandbox.test.ink) cover both modes. The full check runs two longer sandbox traces with a separate interpreter budget.

The [library check](scripts/check-library.py) verifies compiler receipts against
every Ink source digest, including modules outside the unit test graph. Add
`--json` to list the modules outside that graph and any compiler failures.
An import alone says nothing about how much of a module the tests exercise.

## Measure the migration

Use the [Studio revision used by Rebirth](https://github.com/siliconjungle/shapeshift-labs-ink-studio/commit/ee23e527e767bd90a47edc8a817c6774dbfd7a83) for comparisons. Set the path to a Studio Git checkout containing that commit. The audit reads the pinned files from Git and leaves the checkout untouched. The original check inventory also needs Node for syntax checking.

```sh
python3 -B scripts/coverage.py --original ../ink-studio
python3 -B scripts/coverage.py --original ../ink-studio --prefix KIT.world --gaps
python3 -B scripts/api_reach.py --original ../ink-studio --gaps
python3 -B scripts/test_reach.py
python3 -B scripts/original_checks.py --original ../ink-studio
python3 -B scripts/paired_checks.py --original ../ink-studio
python3 -B scripts/check_pixel_document.py --ink "${INK:-ink}"
python3 -B scripts/compare_pixel_document.py --original ../ink-studio --ink "${INK:-ink}"
```

Each command accepts `--json` for the full checklist. Use the same revision and selection on both runs. Compare individual rows so new tests, newly mapped code and newly implemented behavior can be distinguished.

| Checklist | What counts | What to do with gaps |
|---|---|---|
| Documented API | One row per canonical function. Callable aliases and namespace aliases are separate. | Use `--list` to see each path. Review the original implementation and add matching public Ink symbols in [the mappings](scripts/coverage). |
| Implementation status | Implemented means the operation exists under Ink types. Partial means only a subset or component is present. Unmapped means the source review has no confirmed match. | Compare arguments, defaults, errors, state changes and outputs. Leave known differences in the partial group. |
| Named tests | The API reach check follows direct calls and helper functions from a named Ink test to each listed implementation. | Verify the assertions and run the tests. A static call path can include a branch the test never takes. |
| Source reach | Each source counts once per group of test imports, including transitive imports and separate shader fixtures. | Inspect sources the tests never import and check the compiled shader output. |
| Original behavior | The original check inventory lists Node registrations, expanded tables, conditional skips and separate CLI self-check sites. | Run equivalent inputs against the original and Ink. Compare observable results before marking a behavior verified. |
| Assertion pairs | Each entry in `scripts/coverage/paired_*.json` links one original registration to an Ink assertion. The checker verifies locations and records what remains different. | Pairing is a source review. Record actual execution separately. |
| Pixel document | The state replay calls every public query and change through the Ink CLI and checks visible results, snapshots, version increments and rejected edits. | Inspect missing actions and failed checks. This measures the Ink API and its protocol. An original editor comparison is a separate check. |
| Pixel comparison | The comparison script runs the pinned original editor operations with Node and sends the same cases through the Ink CLI. It compares paint, selection, transfer and history results. | Exercise additional tools and larger layered or animated documents. Node is needed only for the original test oracle. |

An API row can have many tests and one test can cover several operations. Keep the pass rate for the Ink tests separate from API coverage, game usage and visual comparisons. Store only code and required fixtures in Git. Discard local generated reports after comparing the runs.

The [shadow comparison](tests/quad_shadows.ink) checks the two depth layers
on an odd-sized grid. The script compiles this frame. Rendering it in wgpu
produces green for matching texels and red for differences. Use
[`shadowCombineQuad`](src/render_shadow_quads.ink) for a full-screen pass
with one fragment per texel and fine derivatives. It evaluates the 5×5
minimum with nine reads from the front layer. The [portable
version](src/render_shadow_volume.ink) works without fine derivatives.

| Command | Output |
| --- | --- |
| `scripts/build.sh --shaders` | Gaussian splat and pixel presentation shaders, contour render graph |
| `scripts/build.sh --gpu` | The shaders and WebGPU programs for the Gaussian renderer and frost |
| `scripts/build.sh --pixel` | Native pixel document model |
| `scripts/build.sh --native` | Native libraries for the original Studio core modules |

## Library guide

- [One-bit display](src/pixel_one_bit.ink) computes grayscale and binary output. Bake `thresholds` once per pattern and pass the resulting float bits to the shader. Use `rankIndex` with screen pixels, `directionCells` for a perspective camera or `surfaceCells` for a world-space grid. The [GPU fixture](tests/one_bit_samples.ink) checks axis directions, negative coordinates, depth edges and the cutoff across a 32×32 tile.

- [Live surface staging](src/live_surface_stage.ink) shares one sculpted mesh across cameras and reflections. Pass completed jobs to `finish`, then call `present` with the current pose. An empty update clears the slot without uploading vertices.
- [Particle staging](src/particle_stage.ink) reserves a range in the scene's splat buffer. `rainfall` and `update` advance that range without copying the whole scene. [Burst deformation](src/animation_deform.ink) lets a group of fragments share a launch velocity and retain their individual offsets.
- [ASCII drawing](src/porttype_ascii.ink) prepares a glyph set once and draws a row or a complete picture with the same character mapping.
- [Gaussian projection](src/gaussian.ink) produces a sorted list of ellipses. [Rasterization](src/gaussian_graphics.ink), [contours](src/contour_graphics.ink), the [render graph](src/contour_render.ink) and [pixel presentation](src/present.ink) are authored in Ink. The [wgpu host](native/src) manages the device, buffers and passes.
- [Sculpting](src/sculpt.ink), [sampling](src/sampling.ink), [marks](src/marks.ink) and [baking](src/bake.ink) cover implicit shapes, oriented splats and painted materials. [Textured surfaces](src/textured_surface.ink) and [texture addressing](src/texture_address.ink) provide triangle grids and paint sampling.
- [Terrain](src/terrain.ink), [seeded noise](src/noise.ink), [trees](src/trees.ink), [rails](src/rail.ink) and [frost](src/frost.ink) cover procedural scenery.
- [Rig baking](src/rig_bake.ink), [walking](src/walker.ink) and [locomotion](src/locomotion.ink) supply bind splats, gait, springs and movement.
- [Surface sampling](src/render_sampling.ink) supplies clamped atlas addresses, RGBA interpolation, mip blending and anisotropic footprints. The [device check](tests/render_sampling.ink) draws green when all sampler assertions pass.
- [Splat deformation](src/deform_splats.ink) updates positions and footprint axes together. [Rig deformation](src/rig_deform.ink) and [actor performance](src/actor_performance.ink) handle posed parts and fragment motion.
- [Jelly](src/physics_jelly.ink) drives soft objects from their rest shapes. [Cloth](src/physics_cloth.ink) builds pinned panels for the [constraint solver](src/physics_solver.ink).
- [Story triggers](src/story_triggers.ink) and [story lifecycle](src/story_lifecycle.ink) advance authored branches and objectives. [World memories](src/world_memories.ink) track durable and fading reactions between identified actors.
- [Pixel documents](src/pixel_document.ink) handle indexed artwork, palettes and layers. The [native pixel tools](native/pixel) provide file and command-line access.

See [the migration notes](MIGRATION.md) for the compatibility break and the reference used for comparison.
