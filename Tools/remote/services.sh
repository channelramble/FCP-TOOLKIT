#!/bin/zsh
# services.sh serve <app> | quit | stop
#
# A test copy serves the commands in Final Cut's Services menu instead of the installed helper, and at the end everything goes back.
# macOS lists the entries of one app only for each bundle identifier, so the installed one steps aside in macOS's lists. The app itself is not
# touched. A lock on Application Support keeps the test copy from moving the helper's folder to its new name (Toolkit.moveIn).
# `serve` again takes another build, and starts the clock anew: after 40 minutes without a word everything goes back by itself.
#
# macOS goes back to the installed one by itself, sooner or later, and then starts that for the next command. So before a first start end the
# test copy with `services.sh quit`, which enters it once more, and look who answered: `hands front <bundle identifier>` names the app.
#
# Final Cut's menu follows once Final Cut has been in front. For an edit without Claude, name a stand-in that exists:
# defaults write <bundle identifier> claudeTool <path>. With a path that leads nowhere the helper looks for the real one and asks it.
L=${0:A:h}
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; PBS=/System/Library/CoreServices/pbs
COPY="$HOME/Applications/FCP Toolkit.app"
for INSTALLED in "/Applications/FCP Toolkit.app" "/Applications/FCP Audio Master.app"; do [ -d "$INSTALLED" ] && break; done

lock='import os,fcntl,sys,time
fd=os.open(os.path.expanduser("~/Library/Application Support"),os.O_RDONLY)
if sys.argv[1]=="hold": fcntl.flock(fd,fcntl.LOCK_EX); time.sleep(3600)
try: fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
except BlockingIOError: sys.exit(0)
sys.exit(1)'
quit_copy() {
  pkill -TERM -f "^$COPY/Contents/MacOS"
  for i in {1..20}; do pgrep -qf "^$COPY/Contents/MacOS" || return 0; sleep 0.5; done
  print "the test copy does not go"; return 1
}
forget_watch() { local w=$(cat $L/watch.pid 2>/dev/null); rm -f $L/watch.pid; [ -n "$w" ] && [ "$w" != "$PPID" ] && { pkill -P $w; kill $w } 2>/dev/null }
# Who serves: the paths behind the entries of the helper.
serves() { $PBS -dump 2>/dev/null | grep -oE 'NSBundlePath = "[^"]*(FCP Toolkit|FCP Audio Master)\.app"' | cut -d'"' -f2 | sort -u }

# Enters the test copy in place of the installed one, and looks whether it stands there.
enter() {
  for i in {1..5}; do
    $LS -u "$INSTALLED" > /dev/null 2>&1; $LS -f "$COPY"; $PBS -flush; $PBS -update; sleep 1
    [[ "$(serves)" == "$COPY" ]] && return 0
  done
  print "The test copy does not serve. macOS lists: $(serves)"; return 1
}

case $1 in
serve)
  [ -d "$2/Contents" ] && [ "${2:A}" != "${COPY:A}" ] || { print "serve <a built app that is somewhere else>"; exit 2 }
  pgrep -qf "^$INSTALLED/Contents/MacOS" && { print "The installed helper is running. It goes by itself 15 minutes after its last command."; exit 1 }
  old=$(cat $L/lock.pid 2>/dev/null)
  nohup /usr/bin/python3 -I -c "$lock" hold > /dev/null 2>&1 < /dev/null & print $! > $L/lock.pid
  sleep 0.7; [ -n "$old" ] && kill $old 2>/dev/null; sleep 0.5
  /usr/bin/python3 -I -c "$lock" ask || { print "The folder could not be locked."; kill $(cat $L/lock.pid); rm -f $L/lock.pid; exit 1 }
  forget_watch; nohup zsh -c "sleep 2400; zsh ${(q)L}/services.sh stop" > /dev/null 2>&1 < /dev/null & print $! > $L/watch.pid
  quit_copy || exit 1
  mkdir -p "${COPY:h}"; rm -rf "$COPY"; ditto "$2" "$COPY" || exit 1
  enter || exit 1
  print "The test copy serves: $(defaults read "$COPY/Contents/Info" CFBundleShortVersionString) ($(defaults read "$COPY/Contents/Info" CFBundleVersion)), for 40 minutes.";;
quit) quit_copy && enter;;
stop)
  quit_copy
  $LS -u "$COPY" > /dev/null 2>&1; rm -rf "$COPY"; $LS -f "$INSTALLED"; $PBS -flush; $PBS -update
  [ -f $L/lock.pid ] && kill $(cat $L/lock.pid) 2>/dev/null; rm -f $L/lock.pid
  sleep 1; print "Serves again: $(serves)"
  forget_watch;;
*) print "serve <app> | quit | stop"; exit 2;;
esac
