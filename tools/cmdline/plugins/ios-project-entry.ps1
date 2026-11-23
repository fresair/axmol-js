# Copyright (c) 2026 Ye Liangqi (axmol-js contributions and modifications).
# SPDX-License-Identifier: MIT

function resolve_axmol_ios_path($path, $base_dir) {
    $full_path = [IO.Path]::GetFullPath($path, $base_dir)
    $root = [IO.Path]::GetPathRoot($full_path)
    $resolved = $root
    foreach ($part in $full_path.Substring($root.Length).Split('/', [StringSplitOptions]::RemoveEmptyEntries)) {
        $resolved = Join-Path $resolved $part
        $item = Get-Item -LiteralPath $resolved -Force -ErrorAction SilentlyContinue
        if ($item.LinkType -eq 'SymbolicLink') {
            $resolved = $item.ResolveLinkTarget($true).FullName
        }
    }
    return $resolved
}

function read_axmol_ios_cmake_options($configure_args, $base_dir) {
    $result = @{build = $null; source = $null; generator = $null; install = $null; preset = $false}
    $names = @{B = 'build'; S = 'source'; G = 'generator'}
    for ($index = 0; $index -lt $configure_args.Count; $index++) {
        $argument = $configure_args[$index]
        if ($argument -cmatch '^-([BSG])(.*)$') {
            $name = $names[$Matches[1]]
            $value = $Matches[2].Trim()
            if (!$value -and $argument.Length -eq 2 -and ++$index -lt $configure_args.Count) {
                $value = $configure_args[$index]
            }
            $result[$name] = $value
        }
        elseif ($argument -cmatch '^-DCMAKE_INSTALL_PREFIX=(.*)$') {
            $result.install = $Matches[1]
        }
        elseif ($argument -cmatch '^--preset(?:=|$)') {
            $result.preset = $true
        }
    }
    foreach ($name in 'build', 'install', 'source') {
        if ($result[$name]) {
            $result[${name} + '_argument'] = $result[$name]
            $result[$name] = resolve_axmol_ios_path $result[$name] $base_dir
        }
    }
    return $result
}

function test_axmol_ios_path_within($path, $directory) {
    return $path -eq $directory -or $path.StartsWith($directory.TrimEnd('/') + '/', [StringComparison]::OrdinalIgnoreCase)
}

function assert_axmol_ios_output_paths($cmake, $apple_dir, $build_dir, $uses_managed_ios_dir, $rebuild) {
    $state_dir = Split-Path -Parent $build_dir
    if ($cmake.build -and !$uses_managed_ios_dir -and
        ($cmake.build -eq $apple_dir -or (test_axmol_ios_path_within $cmake.build $state_dir))) {
        throw "CMake -B '$($cmake.build_argument)' conflicts with the managed iOS project. Select a separate build directory."
    }
    if ($cmake.install -and (test_axmol_ios_path_within $cmake.install $state_dir)) {
        throw "CMAKE_INSTALL_PREFIX '$($cmake.install_argument)' is inside the managed iOS build directory."
    }
    if ($rebuild) {
        foreach ($name in 'build', 'install') {
            $path = $cmake[$name]
            if (!$path -or ($name -eq 'build' -and $uses_managed_ios_dir)) { continue }
            if ([WildcardPattern]::ContainsWildcardCharacters($cmake[${name} + '_argument']) -or
                (test_axmol_ios_path_within $apple_dir $path) -or
                (test_axmol_ios_path_within $path $apple_dir)) {
                throw "Refusing to recursively clean '$path' with -rebuild. Select a build or install directory outside '$apple_dir'."
            }
        }
    }
}

function lock_axmol_ios_project($build_dir) {
    $state_dir = Split-Path -Parent $build_dir
    foreach ($path in $state_dir, $build_dir) {
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if ($item -and (!$item.PSIsContainer -or $item.LinkType)) {
            throw "The iOS build directory must be a real directory: '$path'."
        }
    }
    $null = [IO.Directory]::CreateDirectory($state_dir)
    try {
        $lock = [IO.File]::Open((Join-Path $state_dir 'lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    }
    catch [IO.IOException] {
        throw "Can't lock the iOS build directory '$state_dir'. Another axmol command may be using it. $($_.Exception.Message)"
    }
    try {
        $ignore_path = Join-Path $state_dir '.gitignore'
        if (!(Get-Item -LiteralPath $ignore_path -Force -ErrorAction SilentlyContinue)) {
            [IO.File]::WriteAllText($ignore_path, "*`n")
        }
        return $lock
    }
    catch {
        $lock.Dispose()
        throw
    }
}

function read_axmol_ios_project_cache($build_dir) {
    $values = @{}
    $path = Join-Path $build_dir 'CMakeCache.txt'
    if ([IO.File]::Exists($path)) {
        foreach ($line in [IO.File]::ReadLines($path)) {
            if ($line -cmatch '^(CMAKE_(?:PROJECT_NAME|CACHEFILE_DIR|TOOLCHAIN_FILE)):[^=]+=(.*)$') {
                $values[$Matches[1]] = $Matches[2]
            }
        }
    }
    return $values
}

function publish_axmol_ios_project($apple_dir, $build_dir) {
    $project_name = (read_axmol_ios_project_cache $build_dir).CMAKE_PROJECT_NAME
    if (!$project_name -or [IO.Path]::GetFileName($project_name) -cne $project_name) {
        throw "CMake did not report an iOS Xcode project name in '$build_dir'."
    }
    $bundle = "$project_name.xcodeproj"
    $generated_bundle = Join-Path $build_dir $bundle
    if (!(Test-Path -LiteralPath (Join-Path $generated_bundle 'project.pbxproj') -PathType Leaf)) {
        throw "CMake did not generate the iOS Xcode project '$generated_bundle'."
    }

    $entry = Join-Path $apple_dir $bundle
    $relative_target = [IO.Path]::GetRelativePath($apple_dir, $generated_bundle)
    $existing = Get-Item -LiteralPath $entry -Force -ErrorAction SilentlyContinue
    if ($existing) {
        if ($existing.LinkType -ne 'SymbolicLink' -or $existing.LinkTarget -cne $relative_target) {
            Write-Warning "The Xcode entry '$entry' already exists. Open '$generated_bundle' for the CMake-generated iOS project."
            return
        }
    }
    else {
        $null = [IO.Directory]::CreateSymbolicLink($entry, $relative_target)
    }
    Write-Host "iOS Xcode project: $entry"
}
