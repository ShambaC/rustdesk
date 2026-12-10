set -x
source $HOME/w/src/lib/common.sh
reboot_to_gdm
shot 040a-gdm-before
kbd_rec_start
client_start $W/client155 A1
sleep 30
hostshot 040b-client-at-gdm
shot 040b-gdm-after-autologin
mon "sendkey esc"; sleep 2; mon "sendkey ret"; sleep 3
shot 040c-gdm-pw-prompt
typestr $OSPW; mon "sendkey ret"
sleep 45
vm_state
shot 040d-after-login
hostshot 040d-client
sleep 25
shot 040e-desktop
hostshot 040e-client
pgrep -a rustdesk
collect_logs A
grep -c KEYBOARD_KEY $W/out/logs-A/kbd.log; grep KEYBOARD_KEY $W/out/logs-A/kbd.log | tail -30
