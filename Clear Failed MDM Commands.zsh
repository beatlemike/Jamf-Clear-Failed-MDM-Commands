#!/bin/zsh --no-rcs

####################################################################################################
#
# Clear Failed MDM Commands
#
####################################################################################################
#
# Description
#
#   Clears failed MDM commands for this Mac via the Jamf Pro Classic API so they can re-push.
#
#   API privileges required:
#     Jamf Pro Server Objects > Computers: Read
#     Jamf Pro Server Actions > Flush MDM Commands
#
#   Based on: https://aporlebeke.wordpress.com/2019/01/04/auto-clearing-failed-mdm-commands-for-macos-in-jamf-pro/
#
####################################################################################################
#
# HISTORY
#
#   Version 1.0.0, 12.17.2026, Mike Fredette (@beatlemike)
#
####################################################################################################

####################################################################################################
#
# Global Variables
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Parameters
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

api_user="${4:-""}"          # Parameter 4: API username
api_pass="${5:-""}"          # Parameter 5: API password

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Script
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

script_version="1.0.0"
exit_code=0

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Pro API
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

jamf_url=$(/usr/bin/defaults read /Library/Preferences/com.jamfsoftware.jamf jss_url)
jamf_url="${jamf_url%/}"
api_token=""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Device
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

machine_uuid=$(/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice | /usr/bin/awk -F'"' '/IOPlatformUUID/ {print $4}')
computer_history=""
computer_id=""
failed_count=0

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# User
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Get the logged in user and their home folder
logged_in_user=$(/usr/bin/stat -f %Su /dev/console)
user_home=$(/usr/bin/dscl . -read "/Users/$logged_in_user" NFSHomeDirectory | /usr/bin/awk '{print $2}')

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Use the user's Logs folder if someone's logged in, otherwise the system Logs folder
if [[ -z "$logged_in_user" || "$logged_in_user" == "root" || "$logged_in_user" == "loginwindow" ]]; then
	log_dir="/Library/Logs/ORG"
else
	log_dir="$user_home/Library/Logs/ORG"
fi
log_name="Clear Failed MDM Commands $(/bin/date "+%Y-%m-%d %H.%M.%S").log"
logfile="$log_dir/$log_name"

####################################################################################################
#
# Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Logs a timestamped message to terminal
logMe() {
	local msg="$1"
	local notimestamp="$2"

	if [[ -z "$msg" || -n "$notimestamp" ]]; then
		echo "$msg"
		[[ -n "$logfile" ]] && echo "$msg" >> "$logfile"
		return
	fi

	local ts
	ts=$(date "+%b %e %T")

	echo "$ts $msg"
	[[ -n "$logfile" ]] && echo "$ts $msg" >> "$logfile"
}

# Logs a success message
logSuccess() {
	logMe "✅ $1"
}

# Logs a warning message
logWarn() {
	logMe "⚠️ $1"
}

# Logs an error message
logError() {
	logMe "❌ $1"
}

# Logs the closing banner and exits with the given code
exitScript() {
	logMe ""
	logMe "================================================================" "banner"
	if [[ "$1" -eq 0 ]]; then
		logMe " ✅ Clear Failed MDM Commands Complete" "banner"
	else
		logMe " ❌ Clear Failed MDM Commands Failed ($1)" "banner"
	fi
	logMe "================================================================" "banner"

	exit "$1"
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# API Authentication
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Gets a bearer token using the API username and password
getApiToken() {
	api_token=$(/usr/bin/curl -sf -X POST -u "${api_user}:${api_pass}" "${jamf_url}/api/v1/auth/token" | /usr/bin/jq -r '.token // empty')
}

# Invalidates the bearer token when we're done with it
invalidateToken() {
	[[ -z "$api_token" ]] && return
	/usr/bin/curl -s -X POST -H "Authorization: Bearer ${api_token}" "${jamf_url}/api/v1/auth/invalidate-token" -o /dev/null
	api_token=""
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# MDM Commands
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Pulls this Mac's general info and MDM command history as JSON
getComputerHistory() {
	computer_history=$(/usr/bin/curl -sf -H "Authorization: Bearer ${api_token}" -H "accept: application/json" "${jamf_url}/JSSResource/computerhistory/udid/${machine_uuid}/subset/General&Commands")
}

# Flushes all failed MDM commands for this Mac's Jamf Pro computer ID
clearFailedCommands() {
	/usr/bin/curl -sf -X DELETE -H "Authorization: Bearer ${api_token}" "${jamf_url}/JSSResource/commandflush/computers/id/${computer_id}/status/Failed" -o /dev/null
}

####################################################################################################
#
# Do The Thing
#
####################################################################################################

/bin/mkdir -p "$log_dir"
[[ "$log_dir" == "$user_home"* ]] && /usr/sbin/chown -R "$logged_in_user" "$log_dir"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Begin Log
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "================================================================" "banner"
logMe " Clear Failed MDM Commands v${script_version}" "banner"
logMe "================================================================" "banner"
logMe ""

logSuccess "Logged in user: $logged_in_user"
logSuccess "Hardware UUID: $machine_uuid"
logSuccess "Jamf Pro URL: $jamf_url"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Authentication
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Authentication" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

if [[ -z "$api_user" || -z "$api_pass" ]]; then
	logError "API username or password is missing (Parameters 4 and 5)"
	exitScript 1
fi

getApiToken

if [[ -z "$api_token" ]]; then
	logError "Couldn't get an API token"
	exitScript 1
fi

logSuccess "Got API token"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Lookup
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Lookup" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

getComputerHistory

if [[ -z "$computer_history" ]]; then
	logError "Couldn't pull computer history"
	invalidateToken
	exitScript 1
fi

computer_id=$(/usr/bin/jq -r '.computer_history.general.id' <<< "$computer_history")
failed_count=$(/usr/bin/jq '.computer_history.commands.failed | length' <<< "$computer_history")

if [[ ! "$computer_id" =~ ^[0-9]+$ ]]; then
	logError "Couldn't identify the Jamf Pro computer ID"
	invalidateToken
	exitScript 1
fi

logMe "Computer ID ${computer_id} has ${failed_count} failed MDM command(s)"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Clear Failed Commands
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Clear Failed Commands" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

if [[ "$failed_count" -gt 0 ]]; then
	logMe "Clearing failed MDM commands..."
	if clearFailedCommands; then
		logSuccess "Cleared failed MDM commands"
	else
		logError "Problem clearing failed MDM commands"
		exit_code=1
	fi
else
	logSuccess "No failed MDM commands found"
fi

####################################################################################################
#
# Exit
#
####################################################################################################

invalidateToken
exitScript $exit_code