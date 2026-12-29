#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
ink=${INK:-ink}
# Check the index as well as newly authored files. Generated targets stay
# outside the source tree and are never accepted if staged.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    files=$(git -c core.quotePath=false ls-files --cached --others --exclude-standard)
else
    files=$(find . \( -name build -o -name target -o -name .git \) -prune -o -type f -print)
fi
forbidden=$(printf '%s\n' "$files" | grep -Ei '\.([mc]?[jt]sx?|[jt]sx?\.map|html?|wgsl)$|(^|/)(node_modules/|package(-lock)?\.json$)' || :)
if [ -n "$forbidden" ]; then
    printf '%s\n' "Unexpected host source in Studio" "$forbidden" >&2
    exit 1
fi
if find src tests -type l -o -type f ! -name '*.ink' | grep .; then
    echo "Studio source and tests must be Ink files" >&2
    exit 1
fi
case "${1:-}" in
    --sources) exit 0 ;;
    "") ;;
    *) echo 'Usage: scripts/check.sh [--sources]' >&2; exit 2 ;;
esac
for file in tests/*.test.ink; do
    case "$file" in
        tests/render_stage_scene.test.ink|tests/render_stage_composition.test.ink|\
        tests/render_stage_sources.test.ink|tests/render_stage_curves.test.ink|\
        tests/render_stage_curve_space.test.ink|tests/render_effect_materials.test.ink|\
        tests/render_effect_coated.test.ink|tests/render_effect_emission.test.ink|\
        tests/render_effect_live.test.ink|tests/render_effect_palette_path.test.ink|\
        tests/render_effect_registry.test.ink|tests/render_effect_water.test.ink|\
        tests/render_relight_frame.test.ink|tests/render_splat_scene.test.ink|\
        tests/sculpt_preview.test.ink)
            "$ink" test --deep-tests "$file" ;;
        *) "$ink" test "$file" ;;
    esac
done
python3 -B scripts/check_pixel_document.py --ink "$ink"
scratch=$(mktemp -d)
trap 'rm -r -- "$scratch"' EXIT
printf '[]\n' > "$scratch/no-args.json"
check_trace() {
    trace=$("$ink" run "tests/$1.test.ink" "$2" "$scratch/no-args.json" --evaluation-budget 1800000000)
    if [ "$trace" != true ]; then
        echo "Studio trace failed in $1.$2" >&2
        exit 1
    fi
}
check_trace sand_grid resumed_fire_progression_keeps_the_temperature_and_life_draws
check_trace sandbox local_budget_baked_handover_and_clock_reset
OUT=$scratch sh scripts/build.sh --shaders
"$ink" build-render tests/quad_shadows.ink frame --graphics tests/quad_shadows.ink -o "$scratch/shadow-check"
"$ink" build-render tests/projected_splats.ink frame --graphics tests/projected_splats.ink -o "$scratch/splat-check"
"$ink" build-render tests/render_sampling.ink frame --graphics tests/render_sampling.ink -o "$scratch/sampling-check"
"$ink" build-render tests/render_live_surface.ink frame --graphics tests/render_live_surface.ink -o "$scratch/live-surface-check"
"$ink" build-render tests/spine_samples.ink frame --graphics tests/spine_samples.ink -o "$scratch/spine-check"
"$ink" build-render tests/one_bit_samples.ink frame --graphics tests/one_bit_samples.ink -o "$scratch/one-bit-check"
