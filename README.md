# Casting

Private, proprietary configuration tool for the `chassis` base software stack, written in Racket. It reads one ECU configuration file, validates it against the parameter schema of every module and generates the `<Module>_Cfg.h` and `<Module>_Cfg.c` files that the stack compiles.

**Status: stage 0.** Only scalar module parameters are supported; controller, channel, frame and signal tables follow. Nothing is production ready yet.

This is proprietary software. All rights are reserved by Ren Ji (ren.ji). No licence is granted by access to this repository; see `LICENSE.txt`.

## Usage

```bash
racket casting.rkt version
racket casting.rkt check examples/lidar-demo.rkt
racket casting.rkt generate examples/lidar-demo.rkt --out config/generated
```

Or install it as a package to get the `casting` command:

```bash
raco pkg install --link <this directory>
casting check examples/lidar-demo.rkt
```

## Layout

| Path | Content |
| --- | --- |
| `casting/schema.rkt` | Parameter schema: names, C macros, types, defaults, ranges |
| `casting/config.rkt` | Reading and validating configuration files |
| `casting/generate.rkt` | Rendering `<Module>_Cfg.h` and `<Module>_Cfg.c` |
| `casting/main.rkt` | Command line |
| `examples/` | Synthetic example configuration |
| `docs/config-format.md` | Configuration file format |

## Test

```bash
raco test casting/ test/
```
