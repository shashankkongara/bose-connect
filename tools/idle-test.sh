#!/bin/zsh
# Waits up to two hours for 21 minutes in a row without sound, and reports whether the speaker stayed connected.
# Needs: app running, speaker on, display awake, nothing playing. Reinstalling the app ends the test.
L=~/Library/Logs/BoseConnect.log; P=$(pgrep -x BoseConnect) || { echo "Bose Connect is not running"; exit 1; }
n=$(wc -l < $L); quiet=0; best=0
for i in $(seq 1 240); do sleep 30
  tail -n +$((n+1)) $L | grep -q "audio gone" && { echo "DROPPED after about $((quiet/2)) quiet minutes"; break; }
  [ "$(pgrep -x BoseConnect)" = "$P" ] || { echo "app stopped or restarted, test void"; break; }
  kill -USR1 $P; sleep 1; v=$(tail -5 $L | grep levels | tail -1 | sed -E 's/.* in=([^ ]*) .*/\1/')
  if [ -n "$v" ] && awk "BEGIN{exit !($v+0 < 0.0001)}"; then quiet=$((quiet+1)); else quiet=0; fi
  [ $quiet -gt $best ] && best=$quiet
  [ $quiet -ge 42 ] && { echo "STAYED CONNECTED through 21 quiet minutes"; break; }
done
echo "longest quiet stretch: $((best/2)) min"
