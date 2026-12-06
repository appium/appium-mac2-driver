---
hide:
  - toc

title: Testing in Parallel
---


Parallel execution of multiple Mac2 driver instances is **not supported**.

Access to the macOS accessibility layer is single-threaded, which means that only one UI test is
allowed to run at any time. Similarly, various HID devices, such as a mouse or keyboard, must be
acquired exclusively.

As a result, the driver enforces that at most one session can be active and running. Attempting to
start a new session while another session is already running will terminate the active one, and the
new session will wait until the active one has quit. If the old session does not finish quitting
within 15 seconds, the new session fails to start.

Consider enabling the Appium server's `--session-override` flag, and always quit sessions
explicitly.
