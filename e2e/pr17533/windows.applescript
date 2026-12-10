-- Lists every window of every RustDesk process with its frame.
on run argv
	set out to ""
	tell application "System Events"
		repeat with p in (every process whose name is "RustDesk")
			set pid to unix id of p
			repeat with w in (every window of p)
				set nm to "?"
				try
					set nm to (name of w) as text
				end try
				set fs to "?"
				try
					set fs to (value of attribute "AXFullScreen" of w) as text
				end try
				set {x, y} to position of w
				set {ww, hh} to size of w
				set out to out & "pid " & pid & ": [" & nm & "] at " & x & "," & y & " size " & ww & "x" & hh & " fullscreen=" & fs & linefeed
			end repeat
		end repeat
	end tell
	return out
end run
