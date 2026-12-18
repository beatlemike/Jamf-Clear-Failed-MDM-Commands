<img src="Clear%20Failed%20MDM%20Commands%20Icon.png" alt="Clear Failed MDM Commands" width="128">

# Clear Failed MDM Commands
![platform][platform-Jamf-shield] ![language][language-zshell-shield] ![api][api-Jamf Pro-shield] ![api][api-Jamf Classic-shield]

**macOS** script for use in **Jamf** that clears a Mac computer's failed MDM commands so Jamf Pro can re-push them.

---

## Overview

| Script | Uses API | Reads Command History | Clears Failed Commands | Logs to File | Requires Logged-In User |
|--------|----------|-----------------------|------------------------|--------------|-------------------------|
| Clear Failed MDM Commands | ✅ | ✅ | ✅ | ✅ | ❌ |

---

## Table of Contents

- [What It Does](#what-it-does)
- [Where It Looks](#where-it-looks)
- [How It Works](#how-it-works)
- [Usage](#usage)
- [Notes for Developers](#notes-for-developers)

---

## What It Does

- Gets a bearer token from the Jamf Pro API using the credentials passed in Parameters 4 and 5
- Looks up the Mac computer in Jamf Pro by its hardware UUID
- Counts the failed MDM commands in its command history
- Flushes the failed commands so they can be sent again
- Invalidates the bearer token when it's done

---

## Where It Looks

**Jamf Pro server URL:**
```
/Library/Preferences/com.jamfsoftware.jamf (jss_url)
```

**API endpoints:**
- `POST /api/v1/auth/token`
- `GET /JSSResource/computerhistory/udid/<UUID>/subset/General&Commands`
- `DELETE /JSSResource/commandflush/computers/id/<ID>/status/Failed`
- `POST /api/v1/auth/invalidate-token`

**System-level paths:**
- `/usr/sbin/ioreg` (hardware UUID from `IOPlatformExpertDevice`)
- `/usr/bin/jq` (parses API responses)

**Log file:**
```
~/Library/Logs/ORG/Clear Failed MDM Commands <date>.log
```
Falls back to `/Library/Logs/ORG/` when no one is logged in.

---

## How It Works

1. **Setup**
   - Reads the Jamf Pro URL from the local Jamf preferences and the hardware UUID from `ioreg`
   - Picks the log folder based on whether a user is logged in

2. **Authentication**
   - Exits if Parameter 4 or 5 is empty
   - Requests a bearer token from `/api/v1/auth/token` and exits if none comes back

3. **Lookup**
   - Pulls the General and Commands subsets of the computer history by UUID
   - Grabs the Jamf Pro computer ID and the number of failed commands
   - Exits if the history can't be pulled or the computer ID isn't a number

4. **Clear Failed Commands**
   - If there's at least one failed command, sends a `DELETE` to the command flush endpoint
   - If there are none, logs that and moves on

5. **Exit**
   - Invalidates the bearer token
   - Logs the closing banner and exits `0` on success or `1` on any failure

---

## Usage

Intended to be deployed as a Jamf policy:

- Must be run as root
- Can run from Software Center, a recurring check-in, or a custom trigger
- Requires macOS 15 or later (uses the built-in `/usr/bin/jq`)

**Parameters:**

| Parameter | Variable | Description | Default |
|-----------|----------|-------------|---------|
| 4 | `api_user` | Jamf Pro API username | `""` |
| 5 | `api_pass` | Jamf Pro API password | `""` |

**API privileges required:**
- Jamf Pro Server Objects > Computers: Read
- Jamf Pro Server Actions > Flush MDM Commands

---

## Notes for Developers

- The computer history lookup uses the Classic API, but the token comes from the Jamf Pro API; the Classic API accepts the same bearer token
- The flush endpoint clears **all** failed commands for the computer ID, not individual ones
- `invalidateToken` skips the call if there's no token, so it's safe to call before any `exitScript`
- Based on [Auto-Clearing Failed MDM Commands for macOS in Jamf Pro](https://aporlebeke.wordpress.com/2019/01/04/auto-clearing-failed-mdm-commands-for-macos-in-jamf-pro/)

[platform-Jamf-shield]: https://img.shields.io/badge/platform-Jamf-blue
[language-zshell-shield]: https://img.shields.io/badge/language-zshell-green
[api-Jamf Pro-shield]: https://img.shields.io/badge/api-Jamf_Pro-purple
[api-Jamf Classic-shield]: https://img.shields.io/badge/api-Jamf_Classic-purple