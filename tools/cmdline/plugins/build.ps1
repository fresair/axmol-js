# Copyright (c) 2026 Ye Liangqi (axmol-js contributions and modifications).
# SPDX-License-Identifier: MIT
# This script easy to build win32, linux, winuwp(winrt), ios, tvos, osx, android depends on $AX_ROOT/1k/1kiss.ps1
# usage: pwsh build.ps1 -p <targetPlatform> -a <arch>
# options
#  -p: build target platform: win32,winuwp(winrt),linux,android,osx,ios,tvos,wasm
#      for android: will search ndk in sdk_root which is specified by env:ANDROID_HOME first,
#      if not found, by default will install ndk-r16b or can be specified by option: -cc 'ndk-r23c'
#  -a: build arch: x86,x64,armv7,arm64; for android can be list by ';', i.e: 'arm64;x64'
#  -cc: toolchain: for win32 you can specific -cc clang to use llvm-clang, please install llvm-clang from https://github.com/llvm/llvm-project/releases
#  -xc: additional cmake options: i.e.  -xc '-Dbuild','-DCMAKE_BUILD_TYPE=Release'
#  -xb: additional cross build options: i.e. -xb '--config','Release'
#  -c(configOnly): no build, only generate native project files (vs .sln, xcodeproj)
#  -d: specify project dir to compile, i.e. -d /path/your/project/
#  -f: force generate native project files. Useful if no changes are detected, such as with resource updates.
# examples:
#   - win32:
#     - pwsh build.ps1 -p win32
#     - pwsh build.ps1 -p win32 -cc clang
#   - winuwp: pwsh build.ps1 -p winuwp
#   - linux: pwsh build.ps1 -p linux
#   - android:
#     - pwsh build.ps1 -p android -a arm64
#     - pwsh build.ps1 -p android -a 'arm64;x64'
#   - osx:
#     - pwsh build.ps1 -p osx -a x64
#     - pwsh build.ps1 -p osx -a arm64
#   - ios: pwsh build.ps1 -p ios -a x64
#   - tvos: pwsh build.ps1 -p tvos -a x64
#   - wasm: pwsh build.ps1 -p wasm
# build.ps1 without any arguments:
# - pwsh build.ps1
#   on windows: target platform is win32, arch=x64
#   on linux: target platform is linux, arch=x64
#   on macos: target platform is osx, arch=x64
#
param(
    [switch]$configOnly,
    [switch]$forceConfig
)

$unhandled_args = @()
$embedded_args = @()
$isolated = $false

$options = @{p = $null; a = $null; d = $null; sdk = $null; xt = $null; xc = @(); xb = @(); t = @() }

$optName = $null
foreach ($arg in $args) {
    # Match the complete option so PowerShell does not consume 1kiss's -i.
    if (!$optName -and $arg -eq '-isolated') {
        $isolated = $true
        continue
    }
    $embedded_args += ,$arg
    if (!$optName) {
        if ($arg.StartsWith('-')) {
            $optName = $arg.SubString(1).TrimEnd(':')
        }
        if (!$options.Contains("$optName")) {
            $unhandled_args += $arg
            $optName = $null
            continue
        }
    }
    else {
        if ($options.Contains($optName)) {
            $options[$optName] = $arg
        }
        else {
            $unhandled_args += "-$optName"
            $unhandled_args += $arg
        }
        $optName = $null
    }
}

function translate_array_opt($opt) {
    if ($opt -and $opt -isnot [array]) {
        $opt = "$opt".Split(',')
    }
    return $opt
}

if ($options.xb -isnot [array]) {
    [array]$options.xb = (translate_array_opt $options.xb)
}
if ($options.xc -isnot [array]) {
    [array]$options.xc = (translate_array_opt $options.xc)
}

$AX_ROOT = (Resolve-Path $PSScriptRoot/../../..).Path
$workDir = $(Get-Location).Path
if (!(Test-Path (Join-Path $AX_ROOT 'axmol/axmolver.h.in') -PathType Leaf)) {
    throw "The axmol engine incompleted"
}

$source_proj_dir = if ($options.d) { $options.d } else { $workDir }
$source_proj_dir = (Resolve-Path -LiteralPath $source_proj_dir -ErrorAction Stop).Path
$Global:is_axmol_engine = ($source_proj_dir -eq $AX_ROOT)
$Global:is_axmol_app = !!(Get-ChildItem (Join-Path $source_proj_dir '.axproj*') -Force)
$embedded_root = $null
if ($isolated -or (!$is_axmol_engine -and $is_axmol_app)) {
    . (Join-Path $PSScriptRoot 'embedded-engine.ps1')
    if ($isolated) {
        if ($is_axmol_engine -or !$is_axmol_app -or
            !(Test-Path -LiteralPath (Join-Path $source_proj_dir 'CMakeLists.txt') -PathType Leaf)) {
            throw '-isolated requires an Axmol application project with .axproj and CMakeLists.txt.'
        }
        $embedded_root = Install-AxmolEmbeddedEngine $AX_ROOT $source_proj_dir
    }
    else {
        $embedded_root = Get-AxmolEmbeddedEngine (Join-Path $source_proj_dir 'axmol')
    }
    if ($embedded_root -and $embedded_root -ne $AX_ROOT) {
        $embedded_build = Join-Path $embedded_root 'tools/cmdline/plugins/build.ps1'
        if (Test-Path -LiteralPath $embedded_build -PathType Leaf) {
            # Preserve the selected project's CLI as well as its CMake sources.
            . $embedded_build -configOnly:$configOnly -forceConfig:$forceConfig @embedded_args
            exit $LASTEXITCODE
        }
        # Older isolated projects share the caller's CLI and have local 1kiss.
        $AX_ROOT = $embedded_root
    }
}
$env:AX_ROOT = $AX_ROOT

# 1k/1kiss.ps1
$1k_script = Join-Path $AX_ROOT '1k/1kiss.ps1'
if (!(Test-Path $1k_script -PathType Leaf)) {
    throw "The 1k/1kiss.ps1 not found"
}

$is_android = $options.p -eq 'android'

if($Global:is_axmol_app) {
    $Global:__1k_user_profile = Join-Path $source_proj_dir '.axproj'
}

# the android local.properties generated by android studio
$ax_app_android_profile = Join-Path $source_proj_dir 'proj.android/local.properties'
if (Test-Path $ax_app_android_profile -PathType Leaf) {
    $Global:__1k_android_local_profile = $ax_app_android_profile
}

# start construct full cmd line
$1k_args = @()

$cmake_target = $null
$cm_target_index = $options.xb.IndexOf('--target')
if ($cm_target_index -ne -1) {
    $cmake_target = $options.xb[$cm_target_index + 1]
}

# if cmake target not specified by cmake options, parse axmol cmdline option: -t
if (!$cmake_target -and $options.t) {
    if($options.t -isnot [array]) {
        $options.t = "$($options.t)".Split(',')
    }

    $cmake_target = $options.t[0]
}

if ($is_axmol_engine -and $is_android) {
    if (!$cmake_target) {
        $source_proj_dir = Join-Path $AX_ROOT 'tests/cpp-tests'
    }
    else {
        $builtin_projects = @{
            'cpp-tests'      = 'tests/cpp-tests'
            'fairygui-tests' = 'tests/fairygui-tests'
            'live2d-tests'   = 'tests/live2d-tests'
            'unit-tests'     = 'tests/unit-tests'
            'lua-tests'      = 'tests/lua-tests'
            'js-tests'       = 'tests/js-tests'
        }
        if (!$builtin_projects.Contains($cmake_target)) {
            throw "Unknown builtin project '$cmake_target' for Android."
        }

        $target_dir = $builtin_projects[$cmake_target]
        if ($target_dir) {
            $source_proj_dir = Join-Path $AX_ROOT $builtin_projects[$cmake_target]
        }
    }
    $builtin_profile = Join-Path $source_proj_dir '.axproj'
    if (Test-Path $builtin_profile -PathType Leaf) {
        $Global:__1k_user_profile = $builtin_profile
    }
}

$search_paths = @($source_proj_dir)
function search_proj_file($file_path, $type) {
    foreach ($search_path in $search_paths) {
        $full_path = Join-Path $search_path $file_path
        if (Test-Path $full_path -PathType $type) {
            # $ret_path = if ($type -eq 'Container') { $full_path } else { $search_path }
            return $search_path
        }
    }
    return $null
}

$proj_dir = search_proj_file 'CMakeLists.txt' 'Leaf'
if (!$proj_dir) { throw "The directory $source_proj_dir doesn't contains CMakeLists.txt!" }
$proj_name = (Get-Item $proj_dir).BaseName
if ($embedded_root -and !$cmake_target) {
    # Generated apps name their target in CMake. The enclosing folder can change
    # when an isolated project is moved.
    $appNamePattern = '^\s*(?:(?i:set)\s*\(\s*APP_NAME\s+|(?i:project)\s*\(\s*)"?([A-Za-z0-9._+-]+)"?(?=[\s)])'
    $app_name = Select-String -LiteralPath (Join-Path $proj_dir 'CMakeLists.txt') -CaseSensitive -List -Pattern $appNamePattern
    if ($app_name) { $proj_name = $app_name.Matches[0].Groups[1].Value }
}

$ios_entry_dir = $null
if ($IsMacOS -and
    $options.p -in $null, 'osx', 'mac', 'ios', 'android', 'tvos', 'watchos', 'wasm', 'wasm64' -and
    !($unhandled_args -match '^-(setupOnly|checkOnly|ndkOnly)(:|$)')) {
    . (Join-Path $PSScriptRoot 'ios-project-entry.ps1')
    $ios_cmake = read_axmol_ios_cmake_options $options.xc $proj_dir
    $ios_source_dir = if ($ios_cmake.source) { $ios_cmake.source } else { $proj_dir }
    $apple_dir = resolve_axmol_ios_path 'proj.ios_mac' $ios_source_dir
    $ios_rebuild = $unhandled_args -match '^-rebuild(:|$)'
    if ($ios_cmake.source) {
        $original_apple_dir = resolve_axmol_ios_path 'proj.ios_mac' $proj_dir
        if ($original_apple_dir -ne $apple_dir -and (Test-Path -LiteralPath $original_apple_dir -PathType Container)) {
            assert_axmol_ios_output_paths $ios_cmake $original_apple_dir (Join-Path $original_apple_dir '.axmol-ios-build/device') $false $ios_rebuild
        }
    }
    if ($ios_source_dir -ne $AX_ROOT -and
        (Test-Path -LiteralPath (Join-Path $ios_source_dir 'CMakeLists.txt') -PathType Leaf) -and
        (Test-Path -LiteralPath $apple_dir -PathType Container)) {
        $ios_build_dir = Join-Path $apple_dir '.axmol-ios-build/device'
        $uses_managed_ios_dir = $options.p -eq 'ios' -and
            $options.a -in $null, 'arm64' -and $options.sdk -notmatch '^sim' -and
            $options.xt -in $null, 'cmake' -and $ios_cmake.generator -in $null, 'Xcode' -and
            (!$ios_cmake.build -or $ios_cmake.build -eq $ios_build_dir) -and !$ios_cmake.preset -and
            !($options.xc -cmatch '^-D($|(?:ARCHS|PLAT|SIMULATOR|CMAKE_SYSTEM_NAME|CMAKE_TOOLCHAIN_FILE|CMAKE_OSX_ARCHITECTURES|CMAKE_OSX_SYSROOT|CMAKE_XCODE_GENERATE_SCHEME)(:.*)?=)|^--toolchain')
        assert_axmol_ios_output_paths $ios_cmake $apple_dir $ios_build_dir $uses_managed_ios_dir $ios_rebuild
        if ($uses_managed_ios_dir) {
            $ios_entry_dir = $apple_dir
        }
        elseif (xcrun --sdk iphoneos --show-sdk-path 2>$null) {
            # Configure the device entry independently of the primary platform's options.
            & $PSCommandPath -configOnly -forceConfig:$forceConfig -p ios -a arm64 -d $ios_source_dir
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    }
}

# Auto-detect cmake target if not specified:
# - Non-Axmol engine project: use project name as target
# - Axmol engine project: use 'axmol-sdk' (engine + enabled extensions)
# Store the inferred target in options.t for use by the main script (1kiss.ps1)
if (!$cmake_target) {
    if (!$is_axmol_engine) {
        $cmake_target = $proj_name
    }
    else {
        $cmake_target = 'axmol-sdk'
        if (!$configOnly) {
            Write-Warning "Default build target updated: 'cpp-tests' -> 'axmol-sdk'. To build tests, use '-t cpp-tests' explicitly."
        }
    }
    $options.t = @($cmake_target)
}

$use_gradle = $is_android -and (Test-Path $(Join-Path $proj_dir 'proj.android/gradlew') -PathType Leaf)
if ($use_gradle) {
    $1k_args += '-xt', 'proj.android/gradlew'
}

if (!$use_gradle) {
    if ($is_android -and !"$($options.xc)".Contains('-DANDROID_STL')) {
        $options.xc += '-DANDROID_STL=c++_shared'
    }
    if ($embedded_root -and (!$options.xt -or $options.xt -eq 'cmake')) {
        $options.xc += "-D_AX_ROOT:PATH=$embedded_root"
    }
}
else {
    # android gradle
    # engine ci
    if ($is_axmol_engine) {
        $options.xc += "-PKEY_STORE_FILE=$AX_ROOT/tools/cmdline/plugins/axmol-ci.jks", '-PKEY_STORE_PASSWORD=axmol-ci', '-PKEY_ALIAS=axmol-ci', '-PKEY_PASSWORD=axmol-ci'
    }
}

$ios_lock = $null
try {
    if ($ios_entry_dir) {
        $ios_lock = lock_axmol_ios_project $ios_build_dir
        $ios_cache = read_axmol_ios_project_cache $ios_build_dir
        $ios_toolchain = Join-Path $AX_ROOT '1k/ios.cmake'
        if (($ios_cache.CMAKE_CACHEFILE_DIR -and $ios_cache.CMAKE_CACHEFILE_DIR -cne $ios_build_dir) -or
            ($ios_cache.CMAKE_TOOLCHAIN_FILE -and $ios_cache.CMAKE_TOOLCHAIN_FILE -cne $ios_toolchain)) {
            # CMake records the build and toolchain paths. Refresh after moving either.
            $options.xc += '--fresh'
            $forceConfig = $true
        }
        elseif ($ios_cache.CMAKE_PROJECT_NAME -and
            !(Test-Path -LiteralPath (Join-Path $ios_build_dir "$($ios_cache.CMAKE_PROJECT_NAME).xcodeproj/project.pbxproj") -PathType Leaf)) {
            $forceConfig = $true
        }
        $options.xc += '-B', $ios_build_dir, '-DCMAKE_OSX_SYSROOT=iphoneos', '-DCMAKE_XCODE_GENERATE_SCHEME=ON'
    }

    $1k_args += '-d', "$proj_dir", '-prefix', (Join-Path $AX_ROOT 'tools/external')

    $options.Remove('d')
    $1k_args = [System.Collections.ArrayList]$1k_args
    foreach ($option in $options.GetEnumerator()) {
        if ($option.Value) {
            $null = $1k_args.Add("-$($option.Key)")
            $null = $1k_args.Add($option.Value)
        }
    }

    $forward_args = @{}
    if ($configOnly) {
        $forward_args['configOnly'] = $true
    }
    if ($forceConfig) {
        $forward_args['forceConfig'] = $true
    }

    $op_name = @('Generate', 'Build')[!$configOnly]
    . $1k_script @1k_args @forward_args @unhandled_args
    $build_succeeded = $?
    $build_exit_code = $LASTEXITCODE
    # A first build can finish configuration and then stop at device signing.
    # Publish its Xcode project so the developer can open it and select a team.
    if ($ios_entry_dir -and (Test-Path -LiteralPath (Join-Path $ios_build_dir '1k_cache.txt') -PathType Leaf)) {
        publish_axmol_ios_project $ios_entry_dir $ios_build_dir
    }
    if ($build_succeeded -and $build_exit_code -eq 0) {
        $1k.pause("$op_name success")
    } else {
        Write-Error "$op_name fail, ret=$build_exit_code"
    }
}
finally {
    if ($ios_lock) { $ios_lock.Dispose() }
}
exit $build_exit_code
