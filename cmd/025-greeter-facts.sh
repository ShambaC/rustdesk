set -x
source $HOME/w/src/lib/common.sh
vm_state
vm 'for u in $(loginctl list-sessions --no-legend | awk "{print \$3}"); do echo "getent $u: $(getent passwd $u)"; done; grep -E "^(passwd|group):" /etc/nsswitch.conf; cat /etc/gdm3/custom.conf | grep -v "^#" | grep -v "^$"'
shot 025-greeter
