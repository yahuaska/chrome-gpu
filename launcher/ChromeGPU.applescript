-- Chrome GPU: starts Google Chrome with liblegacymetal.dylib injected, so Chrome's
-- ANGLE Metal backend (GPU acceleration) starts on this OCLP Mac.
-- Built into "~/Applications/Chrome GPU.app" by scripts/install.sh.
-- Note: never name a variable "running": it is a reserved AppleScript term (error -10006).

set shim to (POSIX path of (path to home folder)) & "Library/Application Support/LegacyMetalShim/liblegacymetal.dylib"
set chromeBin to "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

set chromeUp to (do shell script "pgrep -x 'Google Chrome' >/dev/null && echo yes || echo no")
if chromeUp is "yes" then
	display dialog "Chrome уже запущен без GPU-ускорения. Закрыть его (Cmd+Q) и перезапустить с ускорением?" buttons {"Отмена", "Перезапустить"} default button "Перезапустить"
	tell application "Google Chrome" to quit
	repeat 50 times
		if (do shell script "pgrep -x 'Google Chrome' >/dev/null && echo yes || echo no") is "no" then exit repeat
		delay 0.2
	end repeat
end if

do shell script "DYLD_INSERT_LIBRARIES=" & quoted form of shim & " " & quoted form of chromeBin & " >/dev/null 2>&1 &"
