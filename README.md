# Casting

Open source configuration tool for the `chassis` base software stack, written in Racket. It reads one ECU configuration file, validates it against the parameter schema of every module and generates the `<Module>_Cfg.h` and `<Module>_Cfg.c` files that the stack compiles.

**Status: stage 1.** Scalar module parameters and the tables of Can (controllers, transmit and receive objects), CanIf (controllers, transmit and receive PDUs), PduR (routes), CanTp (channels, receive and transmit N-SDUs) Dcm (protocol rows, sessions, security levels, data identifiers, services), Dem (events), Fls (parameters), Fee (blocks), NvM (blocks) and Crypto (parameters) SecOC (secured transmit and receive PDUs) and IdsM (rule tables of the intrusion detection) are supported; Com tables follow. Nothing is production ready yet.

Licensed under the Apache License, Version 2.0; see `LICENSE`. You may use, modify and distribute this software under the terms of that licence. It is provided without warranty of any kind.

## Usage

The command line is `casting-cli`. Every command prints JSON and exits with 0 on success, 1 when the operation failed and 2 when the command line itself was wrong.

```bash
racket casting-cli.rkt version
racket casting-cli.rkt check path=examples/lidar-demo.rkt
racket casting-cli.rkt generate path=examples/lidar-demo.rkt out=config/generated
racket casting-cli.rkt explain module=CanTp
racket casting-cli.rkt set path=examples/lidar-demo.rkt module=CanTp table=channel instance=diag field=stmin value=20
racket casting-cli.rkt diff path=examples/lidar-demo.rkt other=examples/other.rkt
```

| Operation | Input | Output | Permission |
| --- | --- | --- | --- |
| `version` | — | version string | read |
| `check` | `path` | list of problems (module, optional parameter, message) | read |
| `generate` | `path`, optional `out` (default `config/generated`) | list of written files | write |
| `explain` | optional `module`, optional `parameter` | module documentation: every parameter and every table field with its macro, type, default and meaning | read |
| `set` | `path`, `module`, and either `parameter` or `table` + `instance` + `field`, `value` | the edited entry: `path`, `line`, `column`, `changed` and the problems of the whole file afterwards | write |
| `diff` | `path`, `other` | list of differences (`added`, `removed` or `changed` per parameter, instance and field), defaults applied | read |

`set` changes only the characters of the one entry, so comments and layout stay as they are; a parameter or field the file does not contain yet is added at the end of its module section or instance. The new text is validated before anything is written: a value the schema rejects is returned as `invalid-value` with the same problem list as `check`, and the file is left untouched.

The same operations are available as a Racket table in `casting/core.rkt` (`call-operation`), so agents and the upcoming desktop GUI call exactly what the command line calls. Install as a package to get the `casting` command:

```bash
raco pkg install --link <this directory>
casting check path=examples/lidar-demo.rkt
```

## Agents

`casting-cli --help` prints the whole operation table as JSON. Every problem carries `line` and `column` of the offending entry and names the closest valid name (`did you mean ...?`), so an agent can fix a configuration without reading the schema; `explain` is the schema. The same table is served over MCP (stdio):

```bash
racket casting-mcp.rkt
```

The workflow, the output rules and the permission model are written down in `docs/agent.md`.

## Layout

| Path | Content |
| --- | --- |
| `casting/core.rkt` | Operation table: inputs, outputs, permissions, error codes |
| `casting/schema.rkt` | Parameter schema: names, C macros, types, defaults, ranges, meaning |
| `casting/config.rkt` | Reading and validating configuration files |
| `casting/generate.rkt` | Rendering `<Module>_Cfg.h` and `<Module>_Cfg.c` |
| `casting/main.rkt` | Command line adapter over `keel/cli` |
| `casting-cli.rkt` | Executable entry |
| `examples/` | Synthetic example configuration |
| `docs/config-format.md` | Configuration file format and command line |

## Test

```bash
raco test casting/ test/
```
