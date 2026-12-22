// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Only deliberate, user-facing errors may cross the bridge. Internal errors
// can contain local paths, project contents or details from the browser.
export class CommandError extends Error {}
