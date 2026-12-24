# Migrating Studio consumers

The [last JavaScript-compatible checkout](https://github.com/siliconjungle/ink-studio-ink/tree/fdd3c3126dfa61c169d84541cc3621a825049ff4) preserves the npm entry point, browser workshop, JS facade, original tests, audit tools and benchmarks. Keep consumers that still need them on that revision. It also preserves the comparison fixtures for porting the remaining behavior.

This branch is an Ink source library. There is no npm installation step. Import the modules from `src` in an Ink program. Generate target code through Ink. Source and tests here must be Ink files. Native adapters for wgpu and file I/O still live under `native`.

Removing the old facade changes the public interface. Features implemented entirely in that facade require new Ink implementations. The former JS API path counts and comparison results do not establish coverage for the Ink library. Match the pinned Studio source used by Slate Crossing before moving a new renderer into the game. Check the original inputs against an Ink test, then run the consuming game with its normal camera and assets.

Use `scripts/check.sh` to run the current Ink tests. The historical tests and older rendered examples remain accessible using the reference above. A source-boundary pass says nothing about visual or behavioral parity.
