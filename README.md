# Ink Studio

Ink Studio is a library of Ink modules for building and rendering scenes. Import the source modules you use. The Ink compiler supplies executable targets and shader output.

[Inkwell Rebirth](https://github.com/siliconjungle/inkwell-ink) is the first consumer for the current rendering work. The priorities come from the calls made by Slate Crossing, including ground contact, painted surfaces, lighting and animated splats.

## Build and check

Use the [Ink compiler at 19d068f6](https://github.com/siliconjungle/ink-lang/commit/19d068f6a2f70eb04a31d120a80f1afd47d2dd73). Set `INK` to the executable if it is outside your PATH.

```sh
scripts/check.sh
scripts/build.sh --shaders
```

The check runs the source boundary, Ink tests and shader compilation. Run `scripts/check.sh --sources` to check the source boundary alone. Use a fresh output directory or set `OUT` for an isolated build. Native hosts expect artifacts in `build/`.

| Command | Output |
| --- | --- |
| `scripts/build.sh --shaders` | Gaussian splat and pixel presentation shaders, contour render graph |
| `scripts/build.sh --gpu` | The shaders and WebGPU programs for the Gaussian renderer and frost |
| `scripts/build.sh --pixel` | Native pixel document model |
| `scripts/build.sh --native` | Native libraries for the original Studio core modules |

## Library guide

- [Gaussian projection](src/gaussian.ink) produces a sorted list of ellipses. [Rasterization](src/gaussian_graphics.ink), [contours](src/contour_graphics.ink), the [render graph](src/contour_render.ink) and [pixel presentation](src/present.ink) are authored in Ink. The [wgpu host](native/src) manages the device, buffers and passes.
- [Sculpting](src/sculpt.ink), [sampling](src/sampling.ink), [marks](src/marks.ink) and [baking](src/bake.ink) cover implicit shapes, oriented splats and painted materials. [Textured surfaces](src/textured_surface.ink) and [texture addressing](src/texture_address.ink) provide triangle grids and paint sampling.
- [Terrain](src/terrain.ink), [seeded noise](src/noise.ink), [trees](src/trees.ink), [rails](src/rail.ink) and [frost](src/frost.ink) cover procedural scenery.
- [Rig baking](src/rig_bake.ink), [walking](src/walker.ink) and [locomotion](src/locomotion.ink) supply bind splats, gait, springs and movement.
- [Pixel documents](src/pixel_document.ink) handle indexed artwork, palettes and layers. The [native pixel tools](native/pixel) provide file and command-line access.

See [the migration notes](MIGRATION.md) for the compatibility break and the reference used for comparison.
