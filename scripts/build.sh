#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
ink=${INK:-ink}
out=${OUT:-build}
mkdir -p "$out"
shaders() {
    "$ink" emit-shader src/present.ink --target wgpu -o "$out/present"
    "$ink" emit-shader src/gaussian_graphics.ink --target wgpu -o "$out/gaussian-graphics"
    "$ink" build-render src/contour_render.ink frame --graphics src/contour_graphics.ink -o "$out/contour-render"
}
native() {
    source="src/$1.ink"
    dest="$out/$2"
    case "$1" in
        bake|rig_bake|texture_address|textured_surface|pixel_document)
            mkdir -p "$dest"
            plan="$dest/bake-request.plan.json"
            "$ink" emit-parameter-loans "$source" -o "$plan"
            "$ink" build "$source" --plan "$plan" --target rust -o "$dest"
            ;;
        *) "$ink" build "$source" --target rust -o "$dest" ;;
    esac
}
case "${1:-}" in
    --shaders) shaders ;;
    --gpu)
        shaders
        "$ink" build src/gaussian.ink --target webgpu -o "$out/gpu"
        "$ink" build src/frost.ink --target webgpu -o "$out/frost-gpu"
        ;;
    --pixel) native pixel_document pixel_document-rust ;;
    ""|--native)
        native gaussian rust
        for name in walker noise terrain sculpt marks sampling bake edit brush material trees rig_bake locomotion rail texture_address textured_surface pixel_document frost; do
            native "$name" "$name-rust"
        done
        ;;
    *) echo 'Usage: scripts/build.sh [--shaders|--gpu|--pixel|--native]' >&2; exit 2 ;;
esac
