# axmol-cmdline


## Vision of axmol-cmdline


A command line tool that lets you create, run, publish, debug, etc… your game. It is the swiss-army knife for axmol.

Examples:

```
# starts a new project called "My Game" for multi-platform

$ axmol new MyGame -l cpp -p dev.axmol.mygame

$ cd MyGame

# Will deploy the project to device and run it
$ axmol run -p android


```

## Native JavaScript projects

After running this checkout's `setup.ps1` and restarting the terminal, use the
same project workflow as C++ and Lua. On an Apple Silicon Mac:

```sh
axmol new -p dev.axmol.hellojs -d ./projects -l js HelloJs
cd ./projects/HelloJs
axmol build -p osx -a arm64
```

This creates a standalone game with native SpiderMonkey startup, `Content/main.js`,
`Content/project.json`, the `cc`/`ccui`/`ccs`/`sp`/`jsb` compatibility scripts,
platform files and a VS Code debugger configuration. It links the production
`axjs` bindings and enables `AX_ENABLE_EXT_JS`; it has no js-tests dependency.
The shared engine setup template selects the engine for C++, Lua and JS alike.

Project creation does not build SpiderMonkey. During the first native configure,
`3rdparty/spidermonkey` imports an existing validated package or automatically
prepares a missing default package from pinned source. A cold build needs
Python 3.9+, curl, patch, make and the platform compiler; it builds an isolated
Python 2.7.18 if the legacy build toolchain needs it. Existing packages need
neither a source download nor Python 2. The default cache is the selected engine's
`cache/js-runtime`; `AX_JS_SPIDERMONKEY_CACHE_DIR` selects another cache and
`AX_JS_SPIDERMONKEY_OFFLINE=ON` requires cached prerequisites. An explicit
`AX_JS_SPIDERMONKEY_ROOT` selects a complete package and is strictly validated,
never automatically built or overwritten. Pass CMake options through `-xc`.
See the [JavaScript template guide](../../templates/js/README.md) for examples.

Supported targets are Android `arm64-v8a`, macOS ARM64, and iOS ARM64 devices
and simulators; ARM64 uses the interpreter and all iOS builds disable JIT.
Android JS builds validate exactly NDK r27d (`27.3.13750724`), API 23 or newer
and `c++_shared`; use the ordinary `axmol build -p android -a arm64` workflow
with that NDK installed or selected by the standard SDK tooling.

For multiple engine checkouts, invoke the intended checkout's
`tools/cmdline/axmol` directly. Shared projects accept explicit CMake
`-D_AX_ROOT=/absolute/path/to/axmol` through `-xc`; this takes precedence over
`AX_ROOT`.

Use `axmol new -isolated` to create a project with local engine sources, or
`axmol build -isolated -d /path/to/YourGame` to embed them in an existing app
before its normal build. Both commands put the sources, dependency recipes,
licenses and CLI under the app's `axmol/` directory. They reuse a complete
embedded engine on later invocations. An app that already has an embedded
engine continues to use it with ordinary `axmol build`.

When embedding from a Git checkout, the CLI copies working-tree versions of
tracked engine files. Stage new engine source files that your changes require
before creating the embedded copy.

For an earlier isolated project built using a shared CLI, run
`axmol build -isolated` once from the matching engine checkout to add the local
CLI. This keeps the existing engine and app files. The command checks the
engine version, CMake configuration and tool recipes before adding the CLI.

After moving an isolated app, run its local CLI from the app directory to
regenerate the native projects.

```sh
./axmol/tools/cmdline/axmol build -p osx -a arm64
```

On Windows use `axmol\tools\cmdline\axmol.bat` with the same build arguments
for the chosen platform. The bundled tool recipes look up or download the
normal platform prerequisites. Build outputs, download caches, local tool
profiles and signing material stay outside the source snapshot.

## Open an iOS device project in Xcode

On a Mac with the iPhoneOS SDK, run this command in an Axmol application that has a `proj.ios_mac` directory.

```sh
axmol build -p ios -a arm64 -c
```

`-c` means configure only. It runs the configuration step as needed and generates or updates the project files. Omit it to compile and link the app. Add `-isolated` to the same command to embed the engine before configuring. After moving the whole application, run `./axmol/tools/cmdline/axmol build -p ios -a arm64 -c` from its new directory to regenerate the Xcode project with the embedded engine.

Open `proj.ios_mac/<CMake-project-name>.xcodeproj`, select the application scheme and an iPhone or iPad, then select your development team for on-device signing. The entry is a relative link to the complete generated Xcode project inside `proj.ios_mac/.axmol-ios-build/device/`. CMake keeps its machine-local files there. Run the generation command again after relocating the application or on a new development machine. Keep handwritten platform sources and resources under version control.

## Machine-readable build results

After a successful CMake or Android Gradle build, the CLI prints one line with the
literal prefix `AXMOL_BUILD_RESULT=` followed by compact JSON. This also applies to
the build stage of `deploy` and `run`. For example:

```text
AXMOL_BUILD_RESULT={"version":1,"buildDir":"D:\\game\\build","config":"Release","targetOS":"win32","targetCPU":"x64","artifacts":[{"target":"MyGame","path":"D:\\game\\build\\bin\\MyGame\\Release\\MyGame.exe"}]}
```

Consumers such as axmol-hub should match the prefix at the start of the line,
parse the remainder as JSON, and also check the process exit code. Do not parse
human-readable success messages. A build result does not indicate that a later
deploy or launch operation succeeded.

| Field | Meaning |
| --- | --- |
| `version` | Protocol version, currently `1`. |
| `buildDir` | Absolute native build directory, or `null` for Gradle builds. |
| `config` | Requested build configuration after resolving CLI options. |
| `targetOS`, `targetCPU` | Resolved target platform and architecture. |
| `artifacts` | Array of objects with a `target` name and an existing absolute `path`. Apple app paths refer to `.app` directories. |

Artifact paths are defined once in `axmol.ps1` by `axmol_artifact_paths`, shared
by build-result reporting, `run` and `deploy`. Direct invocation of the internal
`plugins/build.ps1` script does not print this protocol. Standard layouts:

- Windows: `bin/<target>/<config>/<target>.exe` for Visual Studio and
  Ninja Multi-Config; `bin/<target>/<target>.exe` for single-config Ninja.
- Linux: `bin/<target>/<target>` (with a configuration subdirectory for
  multi-config generators).
- macOS and tvOS use `build/<config>/<target>.app`.
- iOS with Xcode uses `build/<config>-iphoneos/<target>.app` for devices and
  `build/<config>-iphonesimulator/<target>.app` for simulators. Ninja uses
  `bin/<target>/<target>.app`, with an extra configuration directory for Ninja Multi-Config.
- wasm/wasm64: `bin/<target>/<target>.html` (with a configuration subdirectory
  for multi-config generators).
- Android Gradle APK: `proj.android/app/build/outputs/apk/<variant>/`, using
  `output-metadata.json` to locate all output APKs.
- Android Gradle AAB: `.aab` files directly in
  `proj.android/app/build/outputs/bundle/<variant>/`.

The Android variant is `debug` only for the Debug configuration; otherwise it is
`release`, matching the actual Gradle task. Multiple CMake targets and multiple
Android packages can produce multiple artifact entries.

Only existing artifacts in these standard layouts are reported. Custom output
names/directories, WinRT packages, native-only Android builds and library or
aggregate targets such as `axmol-sdk` are not resolved. An empty `artifacts`
array means the build succeeded but no supported artifact was located, not that
the build failed. No recursive artifact search or CMake File API query is used.
Lookup errors produce a warning without changing the original build exit code.

No result line is printed for failed builds, configuration-only invocations or
toolchain-only preparation.

# Devel Info

## Internals

`axmol.ps1` is an script whose only responsability is to call its plugins.
`axmol.bat` will invoke `axmol.ps1` on windows
`axmol` will invoke `axmol.ps1` on Mac OS X and linux

To get a list of all the registered plugins:

```
$ axmol -h
```

To run the "new" plugin:

```
$ axmol new
``` 
