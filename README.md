# Sled

Open-source groovebox for iPhone. Early days: right now it plays one kick drum, to prove the build.

- `Core/` sound engine (C++), `App/` iPhone app (Swift), `Vendor/` other people's open-source code
- Test the sound core on any computer: `./run-core-tests.sh`
- Build the app on a Mac: `brew install xcodegen && xcodegen && open Sled.xcodeproj`

## License and credits

GPL-3.0-or-later. The kick model is from Emilie Gillet's open-source Eurorack code (MIT, see `Vendor/mutable/LICENSE.txt`). Not affiliated with or endorsed by her.
