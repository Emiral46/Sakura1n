#!/bin/bash
os=$(uname)
bin="bin"
if [ "$os" = 'Darwin' ]; then
    bin+="/macos"
elif [ "$os" = 'Linux' ]; then
    bin+="/linux"
else
    echo -e "\033[0;31mERROR: Your operating system is not supported by this tool.\033[0m"
    exit 1
fi
arg="$1"

start_usbmuxd() {
    if pgrep -x usbmuxd >/dev/null; then
        echo -e "Stopping existing usbmuxd process..."
        echo -e "\033[0;33mWARNING: This might prompt for your root password.\033[0m"
        sudo pkill -x usbmuxd
        if [ $? -ne 0 ]; then
            echo -e "\033[0;31mERROR: Failed to stop usbmuxd.\033[0m"
            exit 1
        fi
        sleep 1
    fi
    echo -e "Starting usbmuxd..."
    echo -e "\033[0;33mWARNING: This might prompt for your root password.\033[0m"
    sudo usbmuxd -p
    sleep 2
    if ! pgrep -x usbmuxd >/dev/null; then
        echo -e "\033[0;31mERROR: Failed to start usbmuxd.\033[0m"
        exit 1
    else 
        echo -e "Sucessfully started usbmuxd.\n"
    fi
}

boot_ramdisk() {
    if [ -e work ]; then
        rm -rf work
    fi
    if [ -e 12rd ]; then
        rm -rf 12rd
    fi
    if [ -e sshramdisk ]; then
        rm -rf sshramdisk
    fi

    if [ "$os" = 'Darwin' ]; then
        if ! (system_profiler SPUSBDataType SPUSBHostDataType 2> /dev/null | grep ' Apple Mobile Device (DFU Mode)' >> /dev/null); then
            echo -e "Waiting for device in DFU mode..."
        fi
        while ! (system_profiler SPUSBDataType SPUSBHostDataType 2> /dev/null | grep ' Apple Mobile Device (DFU Mode)' >> /dev/null); do
            sleep 1
        done
    else
        if ! (lsusb 2> /dev/null | grep ' Apple, Inc. Mobile Device (DFU Mode)' >> /dev/null); then
            echo -e "Waiting for device in DFU mode..."
        fi
        while ! (lsusb 2> /dev/null | grep ' Apple, Inc. Mobile Device (DFU Mode)' >> /dev/null); do
            sleep 1
        done
    fi

    cpid=$("$bin"/irecovery -q | grep CPID | sed 's/CPID: //')
    model=$("$bin"/irecovery -q | grep MODEL | sed 's/MODEL: //')
    deviceid=$("$bin"/irecovery -q | grep PRODUCT | sed 's/PRODUCT: //')
    ecid=$("$bin"/irecovery -q | grep ECID | sed 's/ECID: //')
    ipswurl=$(curl -sL "https://api.ipsw.me/v4/device/$deviceid?type=ipsw" | "$bin"/jq '.firmwares | .[] | select(.version=="10.0.1")' | "$bin"/jq -s '.[0] | .url' --raw-output)

    if [ "$cpid" != "0x8960" ] && [ "$cpid" != "0x7000" ] && [ "$cpid" != "0x7001" ] && [ "$cpid" != "0x8000" ] && [ "$cpid" != "0x8001" ] && [ "$cpid" != "0x8003" ]; then
        echo -e "\033[0;31mERROR: $device_id is not supported by this tool.\033[0m"
        echo -e "Sakura1n only supports 64-bit devices running iOS 9.2 to 9.3.4."
        exit 1
    fi

    echo "Exploiting the device with gaster..."
    "$bin"/gaster pwn 
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to enter pwnDFU mode.\033[0m"
        echo -e "Please force reboot the device, put it back to DFU mode, and run the script again."
        exit 1
    else
        echo -e "Successfully entered pwnDFU mode.\n"
    fi

    mkdir work
    mkdir sshramdisk
    "$bin"/img4tool -e -s src/shsh/"${cpid}".shsh -m work/IM4M
    cd work

    echo "Downloading ramdisk files..."
    downloadfailed() {
        echo -e "\033[0;31mERROR: Failed to download files needed for SSH Ramdisk.\033[0m"
        echo -e "Make sure you have a reliable internet connection and enough free space."
        exit 1
    }
    ../"$bin"/pzb -g BuildManifest.plist "$ipswurl" || downloadfailed
    ../"$bin"/pzb -g "$(awk "/""${model}""/{x=1}x&&/iBSS[.]/{print;exit}" BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1)" "$ipswurl" || downloadfailed
    ../"$bin"/pzb -g "$(awk "/""${model}""/{x=1}x&&/iBEC[.]/{print;exit}" BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1)" "$ipswurl" || downloadfailed
    ../"$bin"/pzb -g "$(awk "/""${model}""/{x=1}x&&/DeviceTree[.]/{print;exit}" BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1)" "$ipswurl" || downloadfailed
    ../"$bin"/pzb -g "$(awk "/""${model}""/{x=1}x&&/kernelcache.release/{print;exit}" BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1)" "$ipswurl" || downloadfailed
    if [ "$os" = 'Darwin' ]; then
        ../"$bin"/pzb -g "$(/usr/bin/plutil -extract "BuildIdentities".0."Manifest"."RestoreRamDisk"."Info"."Path" xml1 -o - BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | head -1)" "$ipswurl" || downloadfailed
    else
        ../"$bin"/pzb -g "$(../bin/linux/PlistBuddy BuildManifest.plist -c "Print BuildIdentities:0:Manifest:RestoreRamDisk:Info:Path" | sed 's/"//g')" "$ipswurl" || downloadfailed
    fi
    echo -e "Succesfully downloaded all of the files needed for SSH Ramdisk.\n"
    cd ..

    echo "Patching iBSS..."
    "$bin"/gaster decrypt work/"$(awk "/""${model}""/{x=1}x&&/iBSS[.]/{print;exit}" work/BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | sed 's/Firmware[/]dfu[/]//')" work/iBSS.dec
    "$bin"/iBoot64Patcher work/iBSS.dec work/iBSS.patched
    "$bin"/img4 -i work/iBSS.patched -o sshramdisk/iBSS.img4 -M work/IM4M -A -T ibss
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to patch iBSS.\033[0m"
        exit 1
    else
        echo -e "Succesfully patched iBSS.\n"
    fi

    echo -e "Patching iBEC..."
    "$bin"/gaster decrypt work/"$(awk "/""${model}""/{x=1}x&&/iBEC[.]/{print;exit}" work/BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | sed 's/Firmware[/]dfu[/]//')" work/iBEC.dec
    bootargs="rd=md0 debug=0x2014e -v wdt=-1"
    if [ "$cpid" = "0x7000" ] || [ "$cpid" = "0x7001" ]; then
        bootargs+=" nand-enable-reformat=1 -restore"
    fi
    "$bin"/iBoot64Patcher work/iBEC.dec work/iBEC.patched -b "$bootargs" -n
    "$bin"/img4 -i work/iBEC.patched -o sshramdisk/iBEC.img4 -M work/IM4M -A -T ibec
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to patch iBEC.\033[0m"
        exit 1
    else
        echo -e "Succesfully patched iBEC.\n"
    fi

    echo -e "Patching Kernelcache..."
    "$bin"/img4 -i work/"$(awk "/""${model}""/{x=1}x&&/kernelcache.release/{print;exit}" work/BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1)" -o work/kcache.raw
    "$bin"/KPlooshFinder work/kcache.raw work/kcache.patched
    "$bin"/kerneldiff work/kcache.raw work/kcache.patched work/kc.bpatch
    xargs=()
    if [ "$os" = 'Linux' ]; then
        xargs+=("-J")
    fi
    "$bin"/img4 -i work/"$(awk "/""${model}""/{x=1}x&&/kernelcache.release/{print;exit}" work/BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1)" -o sshramdisk/kernelcache.img4 -M work/IM4M -T rkrn -P work/kc.bpatch "${xargs[@]}" 
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to patch Kernelcache.\033[0m"
        exit 1
    else
        echo -e "Succesfully patched Kernelcache.\n"
    fi

    echo -e "Patching DeviceTree..."
    "$bin"/img4 -i work/"$(awk "/""${model}""/{x=1}x&&/DeviceTree[.]/{print;exit}" work/BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | sed 's|.*/||')" -o sshramdisk/devicetree.img4 -M work/IM4M -T rdtr
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to patch DeviceTree.\033[0m"
        exit 1
    else
        echo -e "Succesfully patched DeviceTree.\n"
    fi

    mkdir 12rd
    ipswurl12=$(curl -sL "https://api.ipsw.me/v4/device/$deviceid?type=ipsw" | "$bin"/jq '.firmwares | .[] | select(.version=="'12.0'")' | "$bin"/jq -s '.[0] | .url' --raw-output)

    echo -e "Patching Restore Ramdisk..."
    patchfailed() {
        echo -e "\033[0;31mERROR: Failed to patch Restore Ramdisk\033[0m"
        echo -e "Make sure you have enough free space in your computer."
        exit 1
    }
    if [ -f src/ssh.tar.gz ]; then
        gzip -d src/ssh.tar.gz
    fi
    if [ "$os" = 'Darwin' ]; then
        "$bin"/img4 -i work/"$(/usr/bin/plutil -extract "BuildIdentities".0."Manifest"."RestoreRamDisk"."Info"."Path" xml1 -o - work/BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | head -1)" -o work/ramdisk.dmg || patchfailed
        hdiutil resize -size 210MB work/ramdisk.dmg || patchfailed
        hdiutil attach -mountpoint /tmp/SSHRD work/ramdisk.dmg -owners off || patchfailed
        cd 12rd
        ../"$bin"/pzb -g BuildManifest.plist "$ipswurl12" || patchfailed
        ../"$bin"/pzb -g "$(/usr/bin/plutil -extract "BuildIdentities".0."Manifest"."RestoreRamDisk"."Info"."Path" xml1 -o - BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | head -1)" "$ipswurl12" || patchfailed
        ../"$bin"/img4 -i "$(/usr/bin/plutil -extract "BuildIdentities".0."Manifest"."RestoreRamDisk"."Info"."Path" xml1 -o - BuildManifest.plist | grep '<string>' |cut -d\> -f2 |cut -d\< -f1 | head -1)" -o ramdisk.dmg || patchfailed
        hdiutil attach -mountpoint /tmp/12rd ramdisk.dmg -owners off || patchfailed
        cp /tmp/12rd/usr/lib/libiconv.2.dylib /tmp/12rd/usr/lib/libcharset.1.dylib /tmp/SSHRD/usr/lib/ || patchfailed
        hdiutil detach -force /tmp/12rd || patchfailed
        cd ..
        rm -rf 12rd
        tar -xf src/ssh.tar -C /tmp/SSHRD/ || patchfailed
        hdiutil detach -force /tmp/SSHRD
        hdiutil resize -sectors min work/ramdisk.dmg
    else
        "$bin"/img4 -i work/"$(bin/linux/PlistBuddy work/BuildManifest.plist -c "Print BuildIdentities:0:Manifest:RestoreRamDisk:Info:Path" | sed 's/"//g')" -o work/ramdisk.dmg || patchfailed
        "$bin"/hfsplus work/ramdisk.dmg grow 100000000 || patchfailed
        "$bin"/hfsplus work/ramdisk.dmg grow 210000000 || patchfailed
        cd 12rd
        ../"$bin"/pzb -g BuildManifest.plist "$ipswurl12" || patchfailed
        ../"$bin"/pzb -g "$(../bin/linux/PlistBuddy BuildManifest.plist -c "Print BuildIdentities:0:Manifest:RestoreRamDisk:Info:Path" | sed 's/"//g')" "$ipswurl12" || patchfailed
        ../"$bin"/img4 -i "$(../bin/linux/PlistBuddy BuildManifest.plist -c "Print BuildIdentities:0:Manifest:RestoreRamDisk:Info:Path" | sed 's/"//g')" -o ramdisk.dmg || patchfailed
        ../"$bin"/hfsplus ramdisk.dmg extract usr/lib/libcharset.1.dylib libcharset.1.dylib || patchfailed
        ../"$bin"/hfsplus ramdisk.dmg extract usr/lib/libiconv.2.dylib libiconv.2.dylib || patchfailed
        ../"$bin"/hfsplus ../work/ramdisk.dmg add libiconv.2.dylib usr/lib/libiconv.2.dylib || patchfailed
        ../"$bin"/hfsplus ../work/ramdisk.dmg add libcharset.1.dylib usr/lib/libcharset.1.dylib || patchfailed
        cd ..
        rm -rf 12rd
        "$bin"/hfsplus work/ramdisk.dmg untar src/ssh.tar || patchfailed
    fi
    "$bin"/img4 -i work/ramdisk.dmg -o sshramdisk/ramdisk.img4 -M work/IM4M -A -T rdsk || patchfailed
    echo -e "Succesfully patched Restore Ramdisk."
    echo -e "Succesfully patched all of the necessary boot components.\n"

    echo -e "Booting device into SSH Ramdisk..."
    rm -rf work
    "$bin"/gaster reset > /dev/null
    echo -e "Sending iBSS..."
    "$bin"/irecovery -f sshramdisk/iBSS.img4
    sleep 2
    echo -e "Sending iBEC..."
    "$bin"/irecovery -f sshramdisk/iBEC.img4
    sleep 2
    echo -e "Sending ramdisk..."
    "$bin"/irecovery -f sshramdisk/ramdisk.img4
    "$bin"/irecovery -c ramdisk
    echo -e "Sending DeviceTree..."
    "$bin"/irecovery -f sshramdisk/devicetree.img4
    "$bin"/irecovery -c devicetree
    echo -e "Sending Kernelcache..."
    "$bin"/irecovery -f sshramdisk/kernelcache.img4
    echo -e "Now booting the device..."
    "$bin"/irecovery -c bootx
    sleep 6
    rm -rf sshramdisk

    "$bin"/iproxy 2222 22 &>/dev/null &
    ssh-keygen -R '[127.0.0.1]:2222' &>/dev/null
    if ! "$bin"/sshpass -p 'alpine' ssh -o StrictHostKeyChecking=accept-new -p 2222 root@127.0.0.1 "exit"; then
        echo -e "\033[0;31mERROR: Unable to connect to the SSH.\033[0m"
        killall iproxy &>/dev/null
        exit 1
    fi

    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/mount_hfs /dev/disk0s1s1 /mnt1"
    iosversion=$("$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "sed -n '/<key>ProductVersion<\/key>/{ n; s/.*<string>\(.*\)<\/string>.*/\1/p; }' /mnt1/System/Library/CoreServices/SystemVersion.plist")
    echo -e "Detected $deviceid running iOS $iosversion."
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
    if [ "$(echo "$iosversion" | cut -d. -f1)" -ne 9 ] || [ "$(echo "$iosversion" | cut -d. -f2)" -lt 2 ] || [ "$(echo "$iosversion" | cut -d. -f3)" -gt 4 ]; then
        echo -e "\033[0;31mERROR: Your iOS version is not supported by this tool.\033[0m"
        echo -e "Sakura1n only supports iOS versions 9.2 through 9.3.4."
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        echo -e ""
    fi 
}

backup_rootfs() {
    if [ ! -e src/rootfs ]; then
        mkdir src/rootfs
    fi
    if [ -f src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz ]; then
        echo "Root filesystem has already been backed up for this device."
    else
        echo -e "Backing up the root filesystem of the device."
        echo -e "\033[0;33mWARNING: This will take some time. Be patient!\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "dd if=/dev/disk0s1s1 bs=64k | gzip -1" > src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz
        if [ $? -ne 0 ]; then
            echo -e "\033[0;31mERROR: Failed to back up the root filesystem.\033[0m"
            echo -e "Make sure you have at least 3GB free space in your computer."
            "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
            killall iproxy &>/dev/null
            rm src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz
            exit 1
        fi
        echo -e "Verifying the file integrity of the backup"
        gzip -t src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz
        if [ $? -ne 0 ]; then
            echo -e "\033[0;31mERROR: Unable to verify the integrity of the backup.\033[0m"
            "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
            killall iproxy &>/dev/null
            rm src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz
            exit 1
        else
            echo -e "Sucessfully backed up the root filesystem.\n"
        fi
    fi 
}

install_jailbreak() {
    echo -e "Jailbreaking device..."
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/mount_hfs /dev/disk0s1s1 /mnt1"
    echo -e "Installing launchctl..."
    "$bin"/sshpass -p 'alpine' scp -P 2222 -O src/jailbreak/launchctl.tar root@127.0.0.1:/mnt1
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "tar --preserve-permissions --no-overwrite-dir -xf /mnt1/launchctl.tar -C /mnt1"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to install launchctl.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/launchctl.tar"
    fi
    echo -e "Installing Cydia..."
    "$bin"/sshpass -p 'alpine' scp -P 2222 -O src/jailbreak/cydia.tar root@127.0.0.1:/mnt1
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "tar --preserve-permissions --no-overwrite-dir -xf /mnt1/cydia.tar -C /mnt1"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to install Cydia.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/cydia.tar"
    fi
    echo -e "Installing OpenSSH..."
    "$bin"/sshpass -p 'alpine' scp -P 2222 -O src/jailbreak/openssh.tar root@127.0.0.1:/mnt1
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "tar --preserve-permissions --no-overwrite-dir -xf /mnt1/openssh.tar -C /mnt1"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to install OpenSSH.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/openssh.tar"
    fi
    echo -e "Installing OpenSSL..."
    "$bin"/sshpass -p 'alpine' scp -P 2222 -O src/jailbreak/openssl.tar root@127.0.0.1:/mnt1
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "tar --preserve-permissions --no-overwrite-dir -xf /mnt1/openssl.tar -C /mnt1"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to install OpenSSL.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/openssl.tar"
    fi
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "touch /mnt1/.sakura1n"
}

install_untether() {
    echo -e "Installing Kok3shi9 Untether..."
    if [ "$arg" = "install_untether" ]; then
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/mount_hfs /dev/disk0s1s1 /mnt1"
    fi
    "$bin"/sshpass -p 'alpine' scp -P 2222 -O src/jailbreak/kok3shi9.tar root@127.0.0.1:/mnt1
    if ! "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "test -d /mnt1/untether"; then
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "mkdir /mnt1/untether"
    fi
    if ! "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "test -f /mnt1/usr/libexec/rtbuddyd_o"; then
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "mv /mnt1/usr/libexec/rtbuddyd /mnt1/usr/libexec/rtbuddyd_o"
    fi
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "tar --preserve-permissions --no-overwrite-dir -xf /mnt1/kok3shi9.tar -C /mnt1"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to install the untether.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/kok3shi9.tar"
    fi
    if [ "$arg" = "install_untether" ]; then
        echo -e "\033[0;32mSuccessfully installed Kok3shi9 Untether.\033[0m"
    else
        echo -e "\033[0;32mSuccessfully jailbroke the device.\033[0m\n"
        echo -e "Your device should now boot back to normal mode jailbroken."
        echo -e "However, to get Cydia fully working, some extra patches have to be applied in normal mode."
        echo -e "Do not unplug your device from the computer yet."
    fi
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
    killall iproxy &>/dev/null
    sleep 1
}

remove_untether() {
    echo -e "Uninstalling Kok3shi9 Untether..."
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/mount_hfs /dev/disk0s1s1 /mnt1"
    if ! "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "test -f /mnt1/usr/libexec/rtbuddyd_o"; then
        echo -e "Kok3shi9 untether is not installed in first place."
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/usr/libexec/rtbuddyd"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "mv /mnt1/usr/libexec/rtbuddyd_o /mnt1/usr/libexec/rtbuddyd"
    fi
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm -r /mnt1/untether"
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "rm /mnt1/--early-boot"
    echo -e "\033[0;32mSuccessfully uninstalled Kok3shi9 Untether.\033[0m"
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/umount /mnt1"
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
    killall iproxy &>/dev/null
    sleep 1
}

fix_cydia() {
    if [ "$os" = 'Darwin' ]; then
        while ! system_profiler SPUSBDataType SPUSBHostDataType 2> /dev/null | grep -Eqi 'iPhone|iPad|iPod' >> /dev/null; do
            sleep 1
        done
    else
        while ! lsusb 2> /dev/null | grep -Eqi 'iPhone|iPad|iPod' >> /dev/null; do
            sleep 1
        done
    fi
    sleep 3
    "$bin"/iproxy 2222 22 &>/dev/null &
    ssh-keygen -R '[127.0.0.1]:2222' &>/dev/null
    if ! "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -o StrictHostKeyChecking=accept-new -p 2222 root@127.0.0.1 "exit"; then
        echo -e "\033[0;31mERROR: Unable to connect to the SSH.\033[0m"
        killall iproxy &>/dev/null
        exit 1
    fi
    if ! "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "test -f /.sakura1n"; then
        echo -e "\033[0;31mERROR: Your device is not jailbroken with Sakura1n.\033[0m"
        killall iproxy &>/dev/null
        exit 1
    fi
    echo "Fixing dpkg..."
    "$bin"/sshpass -p 'alpine' scp -r -o HostKeyAlgorithms=+ssh-rsa -P 2222 -O src/jailbreak/dpkg root@127.0.0.1:/
    if ! "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "test -d /dpkg"; then
        echo -e "\033[0;31mERROR: Unable to find the working dpkg in /dpkg.\033[0m"
        echo -e "Make sure that Sakura1n has installed all of the necessary jailbreak files."
        killall iproxy &>/dev/null
        exit 1
    fi
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "mkdir /dpkg/alternatives"
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "mkdir /dpkg/parts"
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "mkdir /dpkg/updates"
    if "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "test -d /usr/lib/dpkg/info"; then
        "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "rm -r /usr/lib/dpkg/info"
    fi
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "rm -r /usr/lib/dpkg"
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "mv /dpkg /usr/lib"
    if "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "test -d /var/lib"; then
        "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "rm -r /var/lib"
    fi
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "mkdir /var/lib"
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "ln -s /usr/lib/dpkg /var/lib"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Unable to fix dpkg.\033[0m"
        killall iproxy &>/dev/null
        exit 1
    fi
    echo -e "Adding OpenSSH and OpenSSL deb files to Cydia..."
    "$bin"/sshpass -p 'alpine' scp -o HostKeyAlgorithms=+ssh-rsa -P 2222 -O src/jailbreak/sshdeb.tar root@127.0.0.1:/
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "tar --preserve-permissions --no-overwrite-dir -xf /sshdeb.tar -C /"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to transfer OpenSSH and OpenSSL debs to Cydia.\033[0m"
        killall iproxy &>/dev/null
        exit 1
    else
        "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "rm /sshdeb.tar"
    fi
    echo -e "\033[0;32mSuccessfully applied all the jailbreak patches.\033[0m"
    echo -e "Your device should now be fully jailbroken with working Cydia."
    "$bin"/sshpass -p 'alpine' ssh -o HostKeyAlgorithms=+ssh-rsa -p 2222 root@127.0.0.1 "reboot"
    killall iproxy &>/dev/null
}

restore_rootfs() {
    echo "Restoring the device back to its original root filesystem..."
    if [ ! -f src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz ]; then
        echo -e "\033[0;31mERROR: RootFS backup does not exist for this device.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    fi
    echo -e "\033[0;33mWARNING: This will take some time. Be patient!\033[0m"
    gzip -dc src/rootfs/"$ecid"-"$deviceid"-"$iosversion"-rootfs.img.gz | "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "dd of=/dev/disk0s1s1 bs=64k"
    if [ $? -ne 0 ]; then
        echo -e "\033[0;31mERROR: Failed to restore the root filesystem.\033[0m"
        "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
        killall iproxy &>/dev/null
        exit 1
    fi
    echo -e "Sucessfully restored the root filesystem."
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/usr/sbin/nvram oblit-inprogress=5"
    "$bin"/sshpass -p 'alpine' ssh -p 2222 root@127.0.0.1 "/sbin/reboot"
    killall iproxy &>/dev/null
}

stop_usbmuxd() {
    echo -e "Stopping usbmuxd..."
    echo -e "\033[0;33mWARNING: This might prompt for your root password.\033[0m"
    sudo pkill -x usbmuxd
}

if [ -z "$arg" ]; then
    if [ "$os" = 'Linux' ]; then
        start_usbmuxd
    fi
    boot_ramdisk
    backup_rootfs
    install_jailbreak
    install_untether
    fix_cydia
    if [ "$os" = 'Linux' ]; then
        stop_usbmuxd
    fi
    exit 0
elif [ "$arg" = "no_backup" ]; then
    if [ "$os" = 'Linux' ]; then
        start_usbmuxd
    fi
    boot_ramdisk
    install_jailbreak
    install_untether
    fix_cydia
    if [ "$os" = 'Linux' ]; then
        stop_usbmuxd
    fi
    exit 0
elif [ "$arg" = "restore_rootfs" ]; then
    if [ "$os" = 'Linux' ]; then
        start_usbmuxd
    fi
    boot_ramdisk
    restore_rootfs
    if [ "$os" = 'Linux' ]; then
        stop_usbmuxd
    fi
    exit 0
elif [ "$arg" = "fix_cydia" ]; then
    if [ "$os" = 'Darwin' ]; then
        if ! system_profiler SPUSBDataType SPUSBHostDataType 2> /dev/null | grep -Eqi 'iPhone|iPad|iPod' >> /dev/null; then
            echo -e "Waiting for device in normal mode..."
        fi
        fix_cydia
    elif [ "$os" = 'Linux' ]; then
        start_usbmuxd
        if ! lsusb 2> /dev/null | grep -Eqi 'iPhone|iPad|iPod' >> /dev/null; then
            echo -e "Waiting for device in normal mode..."
        fi
        fix_cydia
        stop_usbmuxd
    else
        echo -e "\033[0;31mERROR: Your operating system is not supported by this tool.\033[0m"
        exit 1
    fi
    exit 0
elif [ "$arg" = "install_untether" ]; then
    if [ "$os" = 'Linux' ]; then
        start_usbmuxd
    fi
    boot_ramdisk
    install_untether
    if [ "$os" = 'Linux' ]; then
        stop_usbmuxd
    fi
    exit 0
elif [ "$arg" = "remove_untether" ]; then
    if [ "$os" = 'Linux' ]; then
        start_usbmuxd
    fi
    boot_ramdisk
    remove_untether
    if [ "$os" = 'Linux' ]; then
        stop_usbmuxd
    fi
    exit 0
else 
    echo -e "\033[0;31mERROR: Invalid argument passed.\033[0m"
    exit 1
fi
