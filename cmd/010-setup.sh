set -x
source $HOME/w/src/lib/common.sh
cd $W
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules
sudo udevadm control --reload-rules && sudo udevadm trigger --name-match=kvm
sudo apt-get update -q
sudo DEBIAN_FRONTEND=noninteractive apt-get install -yq qemu-system-x86 qemu-utils cloud-image-utils socat xvfb openbox imagemagick x11-utils xdotool \
  libgtk-3-0t64 libxcb-randr0 libxdo3 libxfixes3 libxcb-shape0 libxcb-xfixes0 libasound2t64 libva2 libva-drm2 libva-x11-2 \
  libgstreamer-plugins-base1.0-0 gstreamer1.0-pipewire libgl1-mesa-dri libegl1 > $W/apt-host.log 2>&1; echo apt=$?
curl -sfLo base.img https://cloud-images.ubuntu.com/releases/resolute/release-20261129/ubuntu-26.04-server-cloudimg-amd64.img
echo "28e6cfe70a195c262710462f8047639f7948b48adcb4a3f1417fe1a53850ab6d  base.img" | sha256sum -c || exit 1
qemu-img create -f qcow2 -F qcow2 -b base.img vm.qcow2 40G
ssh-keygen -q -t ed25519 -N '' -f vmkey
cat > user-data <<EOF
#cloud-config
disable_root: false
ssh_pwauth: false
users:
  - name: alice
    plain_text_passwd: $OSPW
    lock_passwd: false
    shell: /bin/bash
    groups: [sudo]
runcmd:
  - mkdir -p /root/.ssh
  - echo "$(cat vmkey.pub)" > /root/.ssh/authorized_keys
  - chmod 600 /root/.ssh/authorized_keys
EOF
cloud-localds seed.img user-data
qemu-system-x86_64 -enable-kvm -cpu host -smp 3 -m 8192 -device virtio-vga -display none \
  -drive file=vm.qcow2,if=virtio -drive file=seed.img,if=virtio,format=raw \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:21118-:21118 -device virtio-net-pci,netdev=n0 \
  -monitor unix:$W/mon.sock,server,nowait -serial file:$W/out/serial.log -daemonize -pidfile $W/qemu.pid
wait_ssh && vm 'cloud-init status --wait; uname -a; cat /etc/os-release | head -3'
(Xvfb :1 -screen 0 1600x1000x24 > $W/xvfb.log 2>&1 &) ; sleep 2; (DISPLAY=:1 openbox > $W/openbox.log 2>&1 &)
nproc; free -g
