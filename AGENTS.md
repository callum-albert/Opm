# OMP Desktop release workflow

User authorization: after implementing and validating future feature iterations in this repository, commit, push to https://github.com/callum-albert/Opm.git and publish a new GitHub Release without asking for confirmation again. Do not claim a push or release succeeded unless verified remotely.

Use semantic versioning. Update both bundle version fields in Resources/Info.plist before building. Release tags use vX.Y.Z. Publish the DMG, its SHA-256 and the ZIP as release assets. Never commit build outputs, credentials, toolchain caches or node_modules.

Run scripts/test.sh, scripts/package.sh and scripts/dmg.sh for UI-only changes; use scripts/build.sh when engine sources change. Source SDK builds must never fall back to an installed omp. See upstream/source.json for provenance.
