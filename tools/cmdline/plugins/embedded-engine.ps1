# Copyright (c) 2026 Ye Liangqi (axmol-js contributions and modifications).
# SPDX-License-Identifier: MIT

function Assert-AxmolEmbeddedComponentPaths($engineRoot) {
    foreach ($relative in @('axmol', '1k', 'cmake', '3rdparty', 'extensions', 'tools', 'tools/cmdline')) {
        $component = Join-Path $engineRoot $relative
        $item = Get-Item -LiteralPath $component -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Embedded engine '$engineRoot' has a linked '$relative' directory. Restore it as a local directory before embedding Axmol."
        }
    }
}

function Get-AxmolEmbeddedEngine($engineRoot, [switch]$requireCli) {
    $entry = Get-Item -LiteralPath $engineRoot -Force -ErrorAction SilentlyContinue
    if (!$entry) { return }
    if (!$entry.PSIsContainer -or ($requireCli -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Cannot use '$engineRoot' as the embedded engine. Move the existing entry aside before embedding Axmol."
    }

    $required = @('axmol/axmolver.h.in', 'axmol/CMakeLists.txt', '1k/1kiss.ps1',
        'cmake/Modules/AXBuildSet.cmake', '3rdparty/CMakeLists.txt', 'extensions/CMakeLists.txt')
    if ($requireCli) {
        Assert-AxmolEmbeddedComponentPaths $engineRoot
        $required += @('tools/cmdline/axmol.ps1', 'tools/cmdline/axmol', 'tools/cmdline/axmol.bat',
            'tools/cmdline/plugins/build.ps1', '1k/manifest.ps1', '1k/build.profiles', '1k/sources.json', 'LICENSE')
    }
    foreach ($path in $required) {
        if (!(Test-Path -LiteralPath (Join-Path $engineRoot $path) -PathType Leaf)) {
            throw "Embedded engine '$engineRoot' is missing '$path'. Move it aside or restore its missing files before embedding Axmol."
        }
    }
    return $entry.FullName
}

function Test-AxmolEmbeddedExcludedPath($path, [switch]$directory) {
    # These are checked-in upstream sources despite their directory names.
    if ($path -cin @(
        'templates/js/.vscode', 'templates/js/.vscode/extensions.json',
        '3rdparty/tiff/upstream/build', '3rdparty/tiff/upstream/build/CMakeLists.txt'
    ) -or $path -cmatch '^3rdparty/freetype/src/cache(?:/(?:ftc[a-z]+\.[ch]|rules\.mk))?$') {
        return $false
    }
    $directoryPath = if ($directory) { "$path/" } else { $path }
    return (
        $path -match '(^|/)(\.git|\.env[^/]*|\.aws|\.ssh|\.netrc|\.npmrc|local\.properties)(/|$)' -or
        $directoryPath -match '(^|/)(\.gradle|\.cxx|\.idea|\.vs|\.vscode|xcuserdata|__pycache__|node_modules|_x|_deps|[._]?cache|evidence|build|buildsrc|build[-_][^/]+|cmake-build-[^/]+|CMakeFiles|DerivedData|debug|release|bin|obj|out|tmp|secrets|private)/' -or
        $path -match '\.(jks|keystore|pfx|p12|pkcs12|pem|key|mobileprovision|xcuserstate)(\.|$)' -or
        $path -match '\.(apk|aab|ipa|exe|dll|dylib|so|a|lib|pdb|zip|tar|tgz|gz)$' -or
        $path -match '(^|/)(CMakeCache\.txt|CMakeUserPresets\.json|compile_commands\.json|SharedLoader\.java|google-services\.json|GoogleService-Info\.plist)$' -or
        $path -match '^(?:extensions/Live2D/Core|tools/bindings-generator/clang/prebuilt)(/|$)' -or
        $path -match '^axmol/(?:axmolver\.h|renderer/RenderConsts\.h)$' -or
        $path -match '^tools/(?:(?:js-debugger/test|bindings-generator/tests)(?:/|$)|cmdline/plugins/axmol-ci\.)'
    )
}

function Get-AxmolArchiveSourceFiles($sourceRoot, $components) {
    $pending = [System.Collections.Generic.Stack[string]]::new()
    foreach ($component in $components) { $pending.Push($component) }
    # GitHub's clean source archives have no Git index. Restrict discovery to
    # the production components and the formats used by their sources/recipes.
    $extensions = '\.(h|c|cc|cpp|cxx|hpp|hxx|inl|m|mm|s|cppm|tpp|cmake|mk|am|ac|in|hin|cs|csproj|natvis|hlsl|hlsli|vert|frag|sc|dxil|lua|js|py|ps1|sh|bat|pro|java|aidl|gradle|properties|profiles|xml|json|idl|plist|storyboard|xaml|appxmanifest|xsxproj|rc|pch|def|map|version|patch|diff|md|txt|mit|freetype|git|html|gliffy|cin|raw|dat|ambdec|mhr|png|ico|icns|ttf)$'
    while ($pending.Count) {
        $path = $pending.Pop()
        $entry = Get-Item -LiteralPath (Join-Path $sourceRoot $path) -Force -ErrorAction SilentlyContinue
        if (!$entry -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        if (Test-AxmolEmbeddedExcludedPath $path -Directory:$entry.PSIsContainer) { continue }
        if ($entry.PSIsContainer) {
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($entry.FullName)) {
                $pending.Push("$path/$([IO.Path]::GetFileName($child))")
            }
        }
        elseif ($path -match $extensions -or
            $path -match '(^|/)(LICENSE|COPYING|README|VERSION|RELEASE-DATE|BSD-3Clause|ChangeLog|\.gitignore|\.gitkeep|\.clang-format|\.editorconfig)$' -or
            $path -match '^(?:axmol/platform/android/(?:ControllerManualAdapter|java)/libs/[^/]+\.jar|templates/common/proj\.android/gradle/wrapper/gradle-wrapper\.jar|templates/common/proj\.android/gradlew|tools/cmdline/axmol|3rdparty/openal/gsl/include/gsl/[^/.]+)$') {
            $path
        }
    }
}

function Get-AxmolEmbeddedSourceFiles($sourceRoot) {
    $components = @(
        '1k', '3rdparty', 'axmol', 'cmake', 'extensions', 'templates',
        'AUTHORS.md', 'LICENSE', '.clang-format', '.editorconfig', '.gitignore', 'setup.ps1',
        'tools/cmdline', 'tools/js-runtime', 'tools/js-debugger',
        'tools/bindings-generator', 'tools/js-bindings', 'tools/lua-bindings'
    )
    $manifest = 'tools/cmdline/embedded-engine-files.txt'
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($git -and (Test-Path -LiteralPath (Join-Path $sourceRoot '.git'))) {
        # Copy working-tree bytes using the index only as the inventory. Keep
        # ignored files and unrelated untracked files out of the embedded tree.
        $index = & $git.Source -C $sourceRoot ls-files --cached -z -- @components
        if ($LASTEXITCODE -ne 0) { throw "Cannot enumerate Axmol sources in '$sourceRoot' using Git." }
        $deleted = & $git.Source -C $sourceRoot ls-files --deleted -z -- @components
        if ($LASTEXITCODE -ne 0) { throw "Cannot read working-tree deletions in '$sourceRoot'." }
        $removed = [System.Collections.Generic.HashSet[string]]::new(
            [string[]](($deleted -join "`n") -split "`0"), [StringComparer]::Ordinal)
        $paths = @(($index -join "`n") -split "`0" | Where-Object { !$removed.Contains($_) })
        # These launchers can also be used while developing them, before staging.
        $paths += 'tools/cmdline/plugins/embedded-engine.ps1', 'tools/cmdline/plugins/ios-project-entry.ps1'
    }
    else {
        $inventory = Join-Path $sourceRoot $manifest
        $entry = Get-Item -LiteralPath $inventory -Force -ErrorAction SilentlyContinue
        $paths = if ($entry -and !$entry.PSIsContainer -and !($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Get-Content -LiteralPath $inventory -ErrorAction Stop
        } else {
            Get-AxmolArchiveSourceFiles $sourceRoot $components
        }
    }

    $componentPattern = ($components | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $files = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
    foreach ($path in $paths) {
        if (!$path -or $path -eq $manifest) { continue }
        if ($path -cnotmatch "^(?:$componentPattern)(?:/|$)" -or
            $path -match '[:\\\p{Cc}]|(^|/)\.{1,2}(/|$)|//|/$') {
            throw "Invalid path in Axmol's embedded source inventory: '$path'."
        }
        if (Test-AxmolEmbeddedExcludedPath $path) { continue }
        $null = $files.Add($path)
    }
    return $files
}

function Copy-AxmolEmbeddedSourceFiles($sourceRoot, $destination, $files) {
    $directories = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($path in $files) {
        $relativeParent = Split-Path $path -Parent
        if ($relativeParent -and !$directories.Contains($relativeParent)) {
            $parent = $relativeParent
            while ($parent -and $directories.Add($parent)) {
                if ([IO.File]::GetAttributes((Join-Path $sourceRoot $parent)) -band [IO.FileAttributes]::ReparsePoint) {
                    throw "Cannot embed Axmol source through linked directory '$parent'."
                }
                $parent = Split-Path $parent -Parent
            }
            $null = [IO.Directory]::CreateDirectory((Join-Path $destination $relativeParent))
        }
        $source = Join-Path $sourceRoot $path
        if ([IO.File]::GetAttributes($source) -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)) {
            throw "Cannot embed '$path' because it is not a regular source file."
        }
        Copy-Item -LiteralPath $source -Destination (Join-Path $destination $path) -ErrorAction Stop
    }
}

function Install-AxmolLegacyEmbeddedCli($sourceRoot, $target, $stage) {
    Assert-AxmolEmbeddedComponentPaths $target
    $buildInputs = @('axmol/axmolver.h.in', 'cmake/Modules/AXBuildSet.cmake',
        '3rdparty/CMakeLists.txt', 'extensions/CMakeLists.txt',
        '1k/manifest.ps1', '1k/build.profiles', '1k/sources.json')
    foreach ($path in $buildInputs) {
        $legacyInput = Join-Path $target $path
        if (!(Test-Path -LiteralPath $legacyInput -PathType Leaf) -or
            (Get-FileHash -LiteralPath $legacyInput -ErrorAction Stop).Hash -ne
            (Get-FileHash -LiteralPath (Join-Path $sourceRoot $path) -ErrorAction Stop).Hash) {
            throw "Cannot verify that the local CLI matches the legacy engine in '$target'. Build input '$path' differs or is missing. Use the matching Axmol checkout to add the CLI."
        }
    }

    $tools = Join-Path $target 'tools'
    $toolsEntry = Get-Item -LiteralPath $tools -Force -ErrorAction SilentlyContinue
    if ($toolsEntry -and (!$toolsEntry.PSIsContainer -or ($toolsEntry.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Cannot add the local CLI through the existing '$tools' entry. Move it aside to make room for the CLI."
    }
    $packages = @('.clang-format', '.editorconfig', '.gitignore', 'AUTHORS.md', 'LICENSE', 'setup.ps1',
        'templates', 'tools/bindings-generator', 'tools/js-bindings', 'tools/lua-bindings',
        'tools/js-runtime', 'tools/js-debugger', 'tools/cmdline')
    $missing = @(foreach ($package in $packages) {
        $entry = Get-Item -LiteralPath (Join-Path $target $package) -Force -ErrorAction SilentlyContinue
        if (!$entry) { $package }
        elseif ($entry.PSIsContainer -ne ($package -eq 'templates' -or $package.StartsWith('tools/')) -or
            ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Cannot add the local CLI because '$($entry.FullName)' conflicts with a required path."
        }
    })
    if ('tools/cmdline' -notin $missing) { return Get-AxmolEmbeddedEngine $target -RequireCli }

    $packagePattern = ($missing | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $files = @(Get-AxmolEmbeddedSourceFiles $sourceRoot | Where-Object { $_ -cmatch "^(?:$packagePattern)(?:/|$)" })
    Copy-AxmolEmbeddedSourceFiles $sourceRoot $stage $files
    $stagedPackages = @{}
    foreach ($package in $missing) {
        $stagedPackages[$package] = Get-Item -LiteralPath (Join-Path $stage $package) -Force -ErrorAction Stop
    }
    $null = [IO.Directory]::CreateDirectory($tools)
    # Publish the CLI last so every successful launcher has its other inputs.
    foreach ($package in $missing) {
        $staged = $stagedPackages[$package]
        $destination = Join-Path $target $package
        try {
            if ($staged.PSIsContainer) { [IO.Directory]::Move($staged.FullName, $destination) }
            else { [IO.File]::Move($staged.FullName, $destination) }
        }
        catch [IO.IOException] {
            $entry = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue
            if (!$entry -or $entry.PSIsContainer -ne $staged.PSIsContainer -or
                ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw }
        }
    }
    $existing = Get-AxmolEmbeddedEngine $target -RequireCli
    Write-Host "axmol: Added the local CLI to the embedded Axmol engine in '$target'."
    return $existing
}

function Install-AxmolEmbeddedEngine($sourceRoot, $projectDir) {
    $target = Join-Path $projectDir 'axmol'
    $existing = Get-AxmolEmbeddedEngine $target
    if ($existing -and (([IO.File]::GetAttributes($target) -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-Item -LiteralPath (Join-Path $target 'tools/cmdline') -Force -ErrorAction SilentlyContinue))) {
        return Get-AxmolEmbeddedEngine $target -RequireCli
    }

    $stage = Join-Path $projectDir ('.axmol-embed-' + [guid]::NewGuid().ToString('N'))
    try {
        $null = [IO.Directory]::CreateDirectory($stage)
        if ($existing) { return Install-AxmolLegacyEmbeddedCli $sourceRoot $existing $stage }

        $files = @(Get-AxmolEmbeddedSourceFiles $sourceRoot)
        Copy-AxmolEmbeddedSourceFiles $sourceRoot $stage $files
        $inventory = Join-Path $stage 'tools/cmdline/embedded-engine-files.txt'
        [IO.File]::WriteAllLines($inventory, [string[]]$files)
        $null = Get-AxmolEmbeddedEngine $stage -RequireCli
        try {
            # Renaming a complete sibling directory keeps a failed or concurrent
            # copy from replacing an engine owned by the application.
            [IO.Directory]::Move($stage, $target)
        }
        catch [IO.IOException] {
            $existing = Get-AxmolEmbeddedEngine $target -RequireCli
            if ($existing) { return $existing }
            throw
        }
        Write-Host "axmol: Embedded Axmol engine in '$target'."
        return $target
    }
    finally {
        if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
    }
}
