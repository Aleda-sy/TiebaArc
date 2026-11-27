# TiebaArc Repository Notes

- This is a standalone iOS/iPadOS repository. Keep all source, assets, scripts and docs rooted here; do not add Android project files.
- Preserve GPL-3.0 and upstream/third-party license notices.
- Do not add Swift Package Manager dependencies. Vendored dependencies must retain their license files.
- Generated project files come from `python3 scripts/gen_project.py`; edit the generator, then regenerate.
- Use `./scripts/test_offline.sh` for offline XCTest. It selects an available iPhone Simulator dynamically and skips only `NetworkSmokeTests`.
- Use `./scripts/build_ipa.sh` for the adhoc Release IPA. SDK selection follows the active Xcode; never hardcode an SDK/runtime version.
- Keep test videos and fictional demo content out of the Release app target. Verify the IPA before delivery.
- Keep documentation concise: update `README.md` and `docs/CHANGELOG.md`; do not add per-milestone QA or audit reports.
- GitHub HTTP requests from local scripts must use `http://127.0.0.1:7890`. GitHub Actions must not depend on a local proxy or machine-specific paths.
- Never configure a remote or push unless the user explicitly asks.
