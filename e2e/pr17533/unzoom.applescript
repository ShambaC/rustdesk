-- Toggles zoom on the largest window of the given process, as a click on its green button would.
on run argv
	set target to (item 1 of argv) as integer
	tell application "System Events"
		set p to first process whose unix id is target
		set best to missing value
		set bestArea to 0
		repeat with w in (every window of p)
			set {ww, hh} to size of w
			if ww * hh > bestArea then
				set best to contents of w
				set bestArea to ww * hh
			end if
		end repeat
		if best is missing value then return "no window"
		try
			click (first button of best whose subrole is "AXZoomButton")
			return "clicked the zoom button"
		on error e
			set frontmost of p to true
			delay 0.5
			click menu item "Zoom" of menu "Window" of menu bar 1 of p
			return "used Window > Zoom (no zoom button: " & e & ")"
		end try
	end tell
end run
