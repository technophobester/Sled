# Sled

Open-source groovebox for iPhone. Early days: 12 tracks, 64 steps, per-step sound changes, mute and solo, and 81 sound engines work. Song saving, a drum groove map and chord progressions work, with the grooves and progressions loaded from a private file on the phone. Samples, effects and export do not exist yet.

- `Core/` sound engine (C++), `App/` iPhone app (Swift), `Vendor/` other people's open-source code
- Test the sound core on any computer: `./run-core-tests.sh`
- Build the app on a Mac: open `Sled.xcodeproj` in Xcode. After adding files, run `xcodegen` to refresh it.

## License and credits

GPL-3.0-or-later.

- Most sound engines are Emilie Gillet's open-source Eurorack code (MIT, `Vendor/mutable/LICENSE.txt`), with the factory FM presets removed.
- The filters are sst-filters and sst-basic-blocks by the Surge Synth Team (GPL-3.0, `Vendor/surge/LICENSE.md`).
- Processor support for the filters is SIMDe (MIT, `Vendor/surge/simde/COPYING`).

Not affiliated with or endorsed by any of them.
