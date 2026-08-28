# SnapMark Development Rules

## Feature completion gate

Every feature implementation must complete all of the following before it is considered done:

1. Add or update an automated testcase that covers the feature's main behavior and important regression risks.
2. Register the testcase in `Tests/run_functional_tests.py` and document it in `Docs/TestPlan.MD` when the feature changes product behavior.
3. Run the relevant focused test while developing.
4. Run the full automated regression suite with `./Scripts/test.sh --skip-build` after implementation.
5. Run `swift build` for Swift source changes.
6. Fix failures caused by the change. Do not report the feature as complete while required tests are failing.
7. After the release build and full regression suite succeed, publish the built app to `/Applications/SnapMark.app`, stop the previous SnapMark process, and restart the newly installed app. Verify that the running process comes from the installed application. Use `./Scripts/build_app.sh` without `--no-launch` for the standard build-test-publish-restart workflow.
8. In the final handoff, state which build, test, install, and restart commands ran and report their results.

If an automated test cannot reasonably cover a behavior, add the strongest available source-level or smoke test, document the remaining manual verification in `Docs/TestPlan.MD`, and state that limitation explicitly in the handoff.
