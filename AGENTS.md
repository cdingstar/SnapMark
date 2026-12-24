# SnapMark Development Rules

## Feature completion gate

Every feature implementation must complete all of the following before it is considered done:

1. Add or update an automated testcase that covers the feature's main behavior and important regression risks.
2. Register the testcase in `Tests/run_functional_tests.py` and document it in `Docs/TestPlan.MD` when the feature changes product behavior (`SMK-QA-001` / `SMK-QA-003` enforce two-way consistency).
3. While developing and iterating, run only focused verification instead of the full GUI suite:
   - Run `swift build` for Swift source changes.
   - Run targeted tests via `./Scripts/test.sh --skip-build --case <CASE_ID>` (or `--filter <KEYWORD>`), and use `./Scripts/test.sh --static-only` for fast (<1s) full static checks without spawning GUI smoke tests.
   - Do not re-run the same smoke test or the full GUI suite repeatedly without intervening code changes.
4. Fix failures caused by the change. Do not report the feature as complete while required tests are failing.
5. Run the full automated regression suite **once** against the final artifact before handoff:
   - For app/Swift changes that ship to `/Applications/SnapMark.app`, run `./Scripts/build_app.sh` (without `--no-launch`). It performs the release build, codesign, one full automated regression pass against `dist/SnapMark.app` (`./Scripts/test.sh --skip-build --app dist/SnapMark.app`), and then stops the old process, installs to `/Applications/SnapMark.app`, and restarts the app. Do **not** run a separate full `./Scripts/test.sh --skip-build` on the debug build right before `./Scripts/build_app.sh`, as that repeats all GUI smoke tests twice back-to-back.
   - For test/doc/script-only changes where rebuilding/reinstalling the app is not needed, run `./Scripts/test.sh --static-only` (or `./Scripts/test.sh --skip-build` if runtime smoke coverage was modified).
6. When shipping the app, verify that the running process comes from `/Applications/SnapMark.app`.
7. In the final handoff, state which build, test, install, and restart commands ran and report their results.

If an automated test cannot reasonably cover a behavior, add the strongest available source-level or smoke test, document the remaining manual verification in `Docs/TestPlan.MD`, and state that limitation explicitly in the handoff.
