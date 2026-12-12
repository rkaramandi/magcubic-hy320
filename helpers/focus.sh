# Print the focused element's text (or nearest text) on the projector screen.
f() { adb shell "uiautomator dump /sdcard/ui.xml >/dev/null; cat /sdcard/ui.xml" </dev/null | tr '>' '\n' | grep 'focused="true"' | grep -oE '(text|resource-id|bounds)="[^"]*"' | tr '\n' ' '; echo; }
f
for k in "$@"; do adb shell input keyevent $k </dev/null; sleep 1.5; echo -n "$k: "; f; done
