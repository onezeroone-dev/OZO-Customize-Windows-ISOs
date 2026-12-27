# Moving from OZO Windows Installer Customizer

This page is for people who build Windows installer ISOs with [OZO Windows Installer Customizer](https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer) (the `ozo-windows-installer-customizer` script) and want to move to [OZO Customize Windows ISOs](../README.md) (the `ozo-customize-windows-isos` script).

You move by hand: there is no converter. Your old configuration file doesn't work with the new script, but your answer files, drivers and lists of AppX packages do. The two scripts can stay on one computer while you move.

"The old script" below means version 0.1.0, its only release.

## What is different

- **One build folder for each ISO,** instead of one configuration file with a list of jobs. The folder holds a `build.json` and the files that it names. The script builds one ISO each time you run it.
- **The source ISO's SHA-256 hash is required.** The script stops if the file doesn't match it.
- **You choose the output folder and the ISO's name.** The old script saved the ISO beside the source ISO, with a name made from the job's settings.
- **Drivers are added and AppX packages removed.** The old script accepted both lists, but a mistake in it meant that neither did anything. ISOs that you built with it lack the drivers and still have the packages, so expect the new ISO to differ.
- **There is no setting for a logo, icon or wallpaper.** You can still put the files on the ISO, but your answer file must copy them; see [Logo, icon and wallpaper](#logo-icon-and-wallpaper).
- **The answer file and the edition are optional,** like the drivers and AppX packages. The old script needed both.

Both scripts build ISOs that start only on UEFI computers, and both leave the kept edition at index 1.

## Prerequisites

You already have the Deployment Tools of the Windows Assessment and Deployment Kit (ADK). They must be in their default folder, because there is no setting for the path of `oscdimg.exe`.

The new script also needs newer modules: OZO 1.11.0, OZOLogger 1.2.1 and OZOFiles 1.4.0, or later. The old script needed only OZOLogger, in any version. If you have OZOLogger 1.1.0 or earlier, `Install-Module` can't upgrade it, because newer versions are signed with another certificate: follow [the OZOLogger verified-upgrade procedure](https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module/blob/main/Documentation/Verified-Upgrade.md).

The rest is in the README, under [Prerequisites](../README.md#prerequisites) and [Installation](../README.md#installation).

## Where each old setting goes

### Command line

| Old parameter | Now |
|---|---|
| `-Configuration` | `-BuildPath`, the build folder. It has no default. |
| `-NoCleanup` | No equivalent. The script deletes its work folder when it ends, unless a Windows image is still mounted in it. |
| None | `-OutputPath`, the folder for the ISO. Required, and it must exist. |
| None | `-SourcePath`, the source ISO. Required, unless `source.file` in `build.json` names it. |

`-WhatIf` checks a build, the source ISO's hash included, without building anything.

### Paths

| Old key | Now |
|---|---|
| `Paths.TempDir` | No equivalent. The script works in a new folder in `Windows\Temp`, so the free space must be on the Windows drive. |
| `Paths.OscdimgPath` | No equivalent. The script uses `oscdimg.exe` from the ADK's default folder. |

### Jobs

| Old key | Now |
|---|---|
| `Enabled` | No equivalent. Run the script for the build folders you want. |
| `Name` | No equivalent; it was only shown in the log. You can use it as the build folder's name. |
| `OSName`, `Version` and `Edition` | `windows.image.edition`: the three values with spaces between them, such as `"Windows 11 Pro"`. |
| `Feature` and `Build` | No equivalent; they were only part of the ISO's name. Put them in `name` if you want them there. |
| `Files.answerPath` | `windows.media.answerFile` |
| `Files.sourceISOPath` | `-SourcePath`, or `source.file` if the ISO is in the build folder. |
| `Files.logoPath`, `Files.iconPath` and `Files.wallpaperPath` | No equivalent; see [Logo, icon and wallpaper](#logo-icon-and-wallpaper). |
| `Drivers` | `windows.image.drivers` |
| `removeAppxProvisionedPackages` | `windows.image.removeAppx`, with the same names. |

These keys are new, and required: `schemaVersion`, `kind`, `name`, `source.verify` and `source.sha256`. The README describes them under [Keys of build.json](../README.md#keys-of-buildjson).

Copy the files into the build folder: apart from the source ISO, the script uses nothing outside it. In `build.json`, give their paths from the build folder, with `/` between folders: `"drivers/network"`, not `"C:\\Imaging\\Drivers\\network"`.

## What behaves differently

- **Exit codes:** the script exits with `1` when no ISO was built because something was wrong. The old script didn't report a failed job in its exit code. If a scheduled task or another script starts your builds, it can now check the exit code.
- **An ISO that already exists is an error,** with exit code `1`, and nothing is built. The old script skipped the job, listed it as failed and went on with the next one.
- **Mistakes in `build.json` stop the build.** That includes unknown keys, and keys with the wrong capitals.
- **Drivers must be signed,** or the build stops. It also stops at an `.inf` file that isn't a driver, such as `autorun.inf`.
- **An AppX package that can't be removed stops the build.** A name that the edition doesn't have gives a warning, which lists the names it does have.
- **A source ISO with its own `autounattend.xml` is refused** if your build has an answer file.
- **The answer file isn't checked.** The old script refused one that wasn't valid XML; this one copies it as it is.
- **Permissions are checked.** The script warns, but still builds, when another account can change the build folder, a file it uses, the source ISO or the output folder. The README says how to [lock a folder down](../README.md#lock-a-folder-down).
- **Free space is measured for each build.** The old script wanted four times the source ISO's size on the drive with `TempDir`. The new one works out what the build needs on the Windows drive and on the output folder's drive.
- **Spaces are allowed in every path.** The old script refused them in `TempDir` and in the source ISO's path.
- **The finished ISO is returned as a file object,** so another script can use it.

## Logo, icon and wallpaper

The old script read the file names from your answer file and copied your images into the Windows image, in `C:\Windows\System32\OEM`. The new script doesn't do that. If your answer file still names those images, nothing puts them there, and Windows can't find them.

To keep them:

1. Put the images in a folder in the build folder, with the file names that your answer file uses, and add that folder to `windows.media.folders`. They are then on the ISO.
2. Add a command to the `specialize` pass of your answer file that copies them from the ISO:

   ```xml
   <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
       <RunSynchronous>
           <RunSynchronousCommand wcm:action="add">
               <Description>Copy the logo, icon and wallpaper</Description>
               <Order>1</Order>
               <Path>robocopy.exe "D:\Branding" "C:\Windows\System32\OEM"</Path>
           </RunSynchronousCommand>
       </RunSynchronous>
   </component>
   ```

   `D:` is the drive letter that the ISO has while Windows installs. It can be another letter on a computer with more drives.

[OZO Lab's answer file for Windows 11](https://github.com/onezeroone-dev/OZO-Lab/blob/main/Builds/Windows%20Client/Autounattend.xml) copies a folder from its ISO with the same kind of command. The command above, with these folders, hasn't been tested: try it on a virtual machine first.

## Example

### Before: one job in the configuration file

```json
{
  "Paths": {
    "TempDir": "C:\\Imaging\\Temp",
    "OscdimgPath": "C:\\Program Files (x86)\\Windows Kits\\10\\Assessment and Deployment Kit\\Deployment Tools\\amd64\\Oscdimg\\oscdimg.exe"
  },
  "Jobs": [
    {
      "Enabled": true,
      "Name": "Windows 11 Professional 24H2 Build 000 for Dell XPS 15 9530",
      "OSName": "Windows",
      "Version": "11",
      "Edition": "Pro",
      "Feature": "24H2",
      "Build": "000",
      "Files": {
        "answerPath": "C:\\Imaging\\Answer Files\\Windows-11-Pro-24H2-000-Autounattend.xml",
        "sourceISOPath": "C:\\Imaging\\ISO\\Win11_24H2_English_x64.iso",
        "logoPath": "C:\\Imaging\\Media\\OZO-logo.png",
        "iconPath": "C:\\Imaging\\Media\\OZO-icon.png",
        "wallpaperPath": "C:\\Imaging\\Media\\OZO-wallpaper-1900x1200.png"
      },
      "Drivers": [
        "C:\\Imaging\\Drivers\\Dell-XPS-15-9530"
      ],
      "removeAppxProvisionedPackages": [
        "Microsoft.BingNews",
        "Microsoft.MicrosoftSolitaireCollection",
        "Microsoft.ZuneMusic"
      ]
    }
  ]
}
```

The old script saved this ISO as `C:\Imaging\ISO\OZO-Windows-11-Pro-24H2-000.iso`.

### After: a build folder

1. Create the closed folders `C:\ISO Builds` and `D:\ISO`, with `D:\ISO\Custom` in it, as in steps 1 and 2 of the README's [Usage](../README.md#usage). Don't use `C:\Imaging` again: every account on the computer can usually change a folder that was made directly under `C:\`. For the same reason, look through your old files before you copy them, or download the drivers and the source ISO again.

2. In the same Administrator session, copy your files:

   ```powershell
   $Build = "C:\ISO Builds\Dell XPS 15 9530"
   New-Item -ItemType Directory -Path "$Build\drivers", "$Build\branding"
   Copy-Item -LiteralPath "C:\Imaging\Answer Files\Windows-11-Pro-24H2-000-Autounattend.xml" -Destination "$Build\autounattend.xml"
   Copy-Item -LiteralPath "C:\Imaging\Drivers\Dell-XPS-15-9530" -Destination "$Build\drivers" -Recurse
   Copy-Item -Path "C:\Imaging\Media\*" -Destination "$Build\branding"
   Copy-Item -LiteralPath "C:\Imaging\ISO\Win11_24H2_English_x64.iso" -Destination "D:\ISO"
   Get-FileHash -LiteralPath "D:\ISO\Win11_24H2_English_x64.iso"
   ```

   Compare the hash with the one that Microsoft publishes, if there is one.

3. Save this as `C:\ISO Builds\Dell XPS 15 9530\build.json`, with the hash from step 2 in place of the zeros:

   ```json
   {
     "schemaVersion": 1,
     "kind": "windows",
     "name": "windows-11-pro-24h2-000",
     "source": {
       "verify": "sha256",
       "sha256": "0000000000000000000000000000000000000000000000000000000000000000"
     },
     "windows": {
       "media": {
         "answerFile": "autounattend.xml",
         "folders": [
           { "path": "branding", "target": "/Branding" }
         ]
       },
       "image": {
         "edition": "Windows 11 Pro",
         "drivers": [ "drivers/Dell-XPS-15-9530" ],
         "removeAppx": [
           "Microsoft.BingNews",
           "Microsoft.MicrosoftSolitaireCollection",
           "Microsoft.ZuneMusic"
         ]
       }
     }
   }
   ```

4. Add the copy command from [Logo, icon and wallpaper](#logo-icon-and-wallpaper) to `autounattend.xml`. If you don't use those images, leave out the `branding` folder and `folders`.

5. Check the build, then run it, from the folder that holds the script:

   ```powershell
   .\ozo-customize-windows-isos.ps1 -BuildPath "C:\ISO Builds\Dell XPS 15 9530" -SourcePath "D:\ISO\Win11_24H2_English_x64.iso" -OutputPath "D:\ISO\Custom" -WhatIf
   .\ozo-customize-windows-isos.ps1 -BuildPath "C:\ISO Builds\Dell XPS 15 9530" -SourcePath "D:\ISO\Win11_24H2_English_x64.iso" -OutputPath "D:\ISO\Custom"
   ```

The finished ISO is `D:\ISO\Custom\windows-11-pro-24h2-000.iso`. **It can erase the disk of a computer that starts from it, without asking.** Try it on a virtual machine first.

For another job, make another folder in `C:\ISO Builds`. Give each build its own `name`, so that their ISOs can share an output folder.
