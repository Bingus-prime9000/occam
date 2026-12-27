# load the drivers this computer's hardware asks for
find /sys/devices -name modalias -exec cat {} + 2>/dev/null | sort -u |
  xargs modprobe -abq 2>/dev/null || :
