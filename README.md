# Minty

`minty` — a tiny developer tooling CLI for packaging small Swift projects and extracting failing-test context.

> Status: early. Tests define the intended command behaviour. We'll implement features incrementally.

---

## Install / build

```bash
swift build
swift run minty --help      # once implemented, the binary will expose help
````

---

## Commands

> Tests assert the behaviour described below. If you change the behaviour, update tests.

### `pack`

Packs a directory into a small textual blob (placeholder for now).

#### 1. Pack current working directory

```bash
swift run minty pack
```

* Packs the current working directory.
* Writes `minty.txt` in the current directory (if exists, uses `minty-1.txt`, `minty-2.txt`, ...).

#### 2. Pack an explicit path

```bash
swift run minty pack path/to/project
```

* Packs the project at `path/to/project`.
* Writes `minty-<basename>.txt` to the current working directory (e.g. `path/to/MyApp` → `minty-MyApp.txt`).
* On name collision appends `-1`, `-2`, ...

---

### `failures`

Extract failing tests from logs or the latest discovered result.

#### 1. From a given log

```bash
swift run minty failures -l Tests/Logs/SwiftTestFail.log
# or
swift run minty failures --log Tests/Logs/SwiftTestFail.log
```

* Parses the given log and emits a failures report named:
  `minty-failures-<project>-<logbasename>-<flavor>-<timestamp>.txt`

#### 2. Latest discovered log

```bash
swift run minty failures --latest
```

* Auto-discovers the newest `.log` or `.xcresult` in the current directory and parses it.

#### 3. Read from stdin (interactive piping)

Planned behaviour (tests include this scenario):

```bash
swift test 2>&1 | swift run minty failures -
# or, shorthand (planned): `swift run minty f -`
```

* When the log path is `-`, read test output from `stdin` and generate a failures report.

---

## Notes for implementers

* The test-suite (`Tests/MintyTests`) encodes the expected behaviour. Make the minimal changes required to pass the tests in small steps (Pack first, then Failures).
* Pack should prefer text output for now (human-readable blob). Later you can replace the pack blob with a zip or structured archive.
* Failures parsing can start simple (grep `error`/`failed`) and be made more robust later (xcresult parsing, test names, stack traces).

---

## Examples

Pack current dir to a file:

```bash
cd MyApp
swift run minty pack
# -> minty.txt (or minty-1.txt etc)
```

Pack explicit path to a file in current dir:

```bash
swift run minty pack ../OtherApp
# -> minty-OtherApp.txt
```

Failures from a log:

```bash
swift run minty failures -l Tests/Logs/SwiftTestFail.log
```

Failures from latest discovered:

```bash
swift run minty failures --latest
```
