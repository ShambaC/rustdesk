set -x
source $HOME/w/src/lib/common.sh
cd $W
gh release download 1.5.5 -R rustdesk/rustdesk -p 'rustdesk-1.5.5-x86_64.deb' -D $W/deb155 --clobber
sha256sum $W/deb155/*.deb
vmcp $W/deb155/rustdesk-1.5.5-x86_64.deb root@127.0.0.1:/root/rd155.deb
vm 'DEBIAN_FRONTEND=noninteractive apt-get install -yq /root/rd155.deb > /tmp/apt-rd.log 2>&1; echo apt=$?; tail -2 /tmp/apt-rd.log; sleep 5; systemctl is-active rustdesk'
vm_rd_setup
rm -rf $W/client155; dpkg-deb -x $W/deb155/rustdesk-1.5.5-x86_64.deb $W/client155
seed_client_config
