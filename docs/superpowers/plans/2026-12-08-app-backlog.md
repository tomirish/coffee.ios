# Plan: the Coffee app's open todo items

**Status:** plan, 2026-12-08, written in the todo review (Tom: "anything that does not have a spec
or a plan... work on one; blockers go in the plan"). The design behind all of them is
[`../specs/2026-12-06-coffee-app-design.md`](../specs/2026-12-06-coffee-app-design.md). Built the
same day, so not here: "say why when the Worker refuses" (d8db5c8) and the review's 429 sign-out
(531c601).

## 2. Xcode's "Update to recommended settings"

Done 2026-12-09: the five settings where the project differed from Xcode 27.2's new-project
template are in `project.yml` (`settings.base`), and `options.xcodeVersion: "27.2"` writes
`LastUpgradeCheck = 2720`. The build and all 26 tests pass. **Left:** Tom opens the project in
Xcode and checks the warning is gone; anything it still lists goes into `project.yml` the same way.
