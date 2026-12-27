#!/bin/zsh
# untouched.sh [seconds]: ends with 0 when nobody but a test has used the Mac for that long (60 s when nothing is said). `hands` resets the
# Mac's idle time like a person, so a test writes down when it was the one: date +%s > /tmp/mine
need=${1:-60}
idle=$(ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {printf "%d\n", $NF/1000000000; exit}')
since=$(( $(date +%s) - $(cat /tmp/mine 2>/dev/null || print 0) ))
(( idle >= need || idle >= since - 2 )) && exit 0
print "somebody is at the Mac: idle for $idle s, the last test was $since s ago"
exit 75
