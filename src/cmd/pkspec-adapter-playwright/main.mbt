// Thin wrapper for the `pkspec-adapter-playwright` shim binary (Go
// `cmd/pkspec-adapter-playwright/main.go`). The binary name is taken from this
// package directory, so it is referenced verbatim by the Pkl adapter
// `adapterCommand` (e.g. GoTest.pkl / MoonTest.pkl). The cutover build emits
// all five `pkspec-adapter-*` binaries alongside `pkspec`.

///|
async fn main {
  let argv = @sys.get_cli_args()
  // argv[0] is the program name; the shim subcommand starts at argv[1].
  let code = match
    (Ok(@adaptershim.run(@adaptershim.KindPlaywright, argv[1:])) catch {
      error => Err(error)
    }) {
    Ok(code) => code
    Err(e) => {
      let _ = Ok(@stdio.stderr.write(e.to_string() + "\n")) catch {
        error => Err(error)
      }
      1
    }
  }
  @sys.exit(code)
}
