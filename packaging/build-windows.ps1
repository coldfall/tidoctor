param(
  [ValidateSet("Community","Standard")][string]$Edition="Community",
  [string]$RelayUrl=""
)
$ErrorActionPreference="Stop"
$root=Split-Path $PSScriptRoot -Parent
[xml]$versionConfig=Get-Content (Join-Path $root "windows/Directory.Build.props")
$version=$versionConfig.Project.PropertyGroup.TiDoctorReleaseVersion
if (!$version) { throw "Cannot read release version" }
if ($Edition -eq "Standard") {
  $uri=$null
  if (![Uri]::TryCreate($RelayUrl,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -ne "https" -or $uri.UserInfo) {
    throw "Standard requires an HTTPS RelayUrl."
  }
}
$publish=Join-Path $root "dist/windows/$Edition"
$setup=Join-Path $root "dist/windows/setup-$Edition"
$payload=Join-Path $root "dist/windows/payload-$Edition.zip"
New-Item -ItemType Directory -Force (Split-Path $payload -Parent) | Out-Null
dotnet publish (Join-Path $root "windows/TiDoctor/TiDoctor.csproj") -c Release -r win-x64 --self-contained true "-p:Edition=$Edition" "-p:RelayUrl=$RelayUrl" -o $publish
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed" }
Compress-Archive -Path (Join-Path $publish "*") -DestinationPath $payload -Force
dotnet publish (Join-Path $root "windows/Setup/Setup.csproj") -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true "-p:Edition=$Edition" "-p:Payload=$payload" -o $setup
if ($LASTEXITCODE -ne 0) { throw "Setup publish failed" }
Copy-Item (Join-Path $setup "TiDoctorSetup.exe") (Join-Path $root "dist/windows/TiDoctor-$version-Windows-x64-$Edition.exe") -Force
