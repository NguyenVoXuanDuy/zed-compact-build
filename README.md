# Zed 1.32.0 with compact tool activity

This build adds the opt-in `agent.collapse_tool_activity` setting. Consecutive tool calls and thought-only entries appear as one expandable summary. Permission requests remain visible.

The source is official Zed 1.32.0 commit `53049128656d3c46bf910399794d78b2ae83c10e`. The feature comes from Zed pull request [#67427](https://github.com/zed-industries/zed/pull/67427), pinned to contributor commit `30d4c4926bc4991e578effb433adb4c35edaf561`. One permission-notification hunk was adapted to preserve the newer stable version's notification behavior.

The patch does not change dependencies, build scripts, networking, tool permissions, or agent configuration. Build actions and source commits are pinned. The workflow uses a standard GitHub-hosted Windows runner with a read-only token. It does not require personal files, settings, API keys, or repository secrets.

The generated executable is unsigned. The workflow runs the feature tests and Microsoft Defender before uploading the bundle. Source review and antivirus scanning cannot guarantee the absence of malware.

This custom executable disables its own automatic updates so an official update does not silently remove the feature. The existing official installation can still be used normally. Enable `agent.collapse_tool_activity` in settings after installing the custom executable.

The full corresponding source is [official Zed at the pinned commit](https://github.com/zed-industries/zed/tree/53049128656d3c46bf910399794d78b2ae83c10e), together with the included patch. See `LICENSE-GPL` in the source repository.

The build uses the `release-fast` profile with debug symbols disabled, optimization level 1, and two parallel compiler jobs to fit a standard hosted runner. Build artifacts are retained for one day.
