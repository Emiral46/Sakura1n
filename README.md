# Sakura1n
An untethered ramdisk based jailbreak for 64 bit devices running iOS 9.2 to 9.3.4.

## Supported Devices 

<!--- Mobile --->

| Device                      | iOS versions | Device                              | iOS versions |
| -                           | -            | -                                   | -            |
| iPhone 5s                   | 9.2 - 9.3.4  | iPad Air (1st generation)           | 9.2 - 9.3.4  |
| iPhone 6                    | 9.2 - 9.3.4  | iPad Air 2                          | 9.2 - 9.3.4  |
| iPhone 6 Plus               | 9.2 - 9.3.4  | iPad Mini 2                         | 9.2 - 9.3.4  |
| iPhone 6s                   | 9.2 - 9.3.4  | iPad Mini 3                         | 9.2 - 9.3.4  |
| iPhone 6s Plus              | 9.2 - 9.3.4  | iPad Mini 4                         | 9.2 - 9.3.4  |
| iPhone SE (1st generation)  | 9.3 - 9.3.4  | iPad Pro 12.9-inch (1st generation) | 9.2 - 9.3.4  |
| iPod Touch (6th generation) | 9.2 - 9.3.4  | iPad Pro 9.7-inch                   | 9.3 - 9.3.4  |

## Requirements

A computer running macOS or Linux
> If you are using Linux, make sure that usbmuxd is installed. You can install it from your distribution's package manager.

At least 5GB free space in your computer to download ramdisk components and to backup the root filesystem.

## Usage

```
./sakura1n.sh

# Back up the root filesystem (disk0s1s1) and then jailbreak your device.

./sakura1n.sh no_backup

# Jailbreak your device without performing root filesystem backup. (Not recommended)

./sakura1n.sh fix_cydia

# Perform the necessary fixes in normal mode without needing to reinstall jailbreak to get Cydia fully working.

./sakura1n.sh install_untether

# Install Kok3shi9 untether only rather than reinstalling jailbreak (For devices that are pre-jailbroken)

./sakura1n.sh remove_untether

# Remove Kok3shi9 untether.

./sakura1n.sh restore_rootfs

# Restore the backed up root filesystem to the device.
```

## Tools used

Legacy-iOS-Kit by LukeZGD

SSH Ramdisk script by verygenericname

Kok3shi9 Untether by dora2iOS
