// Whitebox tests for the in-process `package://` downloader ported into the
// loader package (phase 3). A loopback `@async_http.Server` serves both a
// metadata JSON endpoint (`packageZipUrl` + `packageZipChecksums.sha256`) and
// the fixture ZIP bytes, so `download_package_uri_to_cache` is exercised end
// to end against the very ZIP `build_fixture_zip` (from `zip_wbtest.mbt`)
// produces.
//
// The critical invariant under test: the extracted files must land at exactly
// the filesystem path `loader.mbt`'s `resolve_package_uri_to_file` resolves the
// same URI against, so a download immediately satisfies the subsequent re-read.

///|
fn hex_of_bytes(b : Bytes) -> String {
  @crypto.bytes_to_hex_string(@crypto.sha256(b))
}

///|
async test "download_package_uri_to_cache extracts at the loader-resolved path" {
  let zip = build_fixture_zip()
  let zip_sha = hex_of_bytes(zip)
  let cache_root = @xfs.tmpdir(prefix="pkspec-download-ok-")
  defer (@xfs.rmdir(cache_root, recursive=true) catch { _ => () })
  @async.with_task_group(group => {
    let server = @async_http.Server(@socket.Addr::parse("127.0.0.1:0"))
    let port = server.addr.port()
    // The downloader derives the metadata URL from the `package://` URI:
    //   package://127.0.0.1:<port>/p/n@1.0.0  ->  http://127.0.0.1:<port>/p/n@1.0.0
    // and the zip URL comes back inside the metadata body.
    let metadata = "{\"packageZipUrl\":\"http://127.0.0.1:\{port}/p.zip\",\"packageZipChecksums\":{\"sha256\":\"\{zip_sha}\"}}"
    group.spawn_bg(() => {
      defer server.close()
      // Request 1: metadata JSON at /p/n@1.0.0
      {
        let (conn, _) = server.accept()
        defer conn.close()
        ignore(conn.read_request())
        conn.skip_request_body()
        conn.send_response(200, "OK")
        conn.write_string(metadata)
        conn.end_response()
      }
      // Request 2: the zip bytes at /p.zip
      let (conn, _) = server.accept()
      defer conn.close()
      ignore(conn.read_request())
      conn.skip_request_body()
      conn.send_response(200, "OK")
      conn.write(zip)
      conn.end_response()
    })
    let uri = "package://127.0.0.1:\{port}/p/n@1.0.0"
    download_package_uri_to_cache(uri, cache_root~)
    // Assert extraction landed at the EXACT path the loader resolves against.
    let a_uri = "package://127.0.0.1:\{port}/p/n@1.0.0#/dir/a.txt"
    let a_path = match resolve_package_uri_to_file(a_uri, cache_root~) {
      Some(p) => p
      None => fail("resolve_package_uri_to_file returned None for \{a_uri}")
    }
    let a = @fs.read_file_to_string(a_path)
    assert_eq(a, "A")
  })
}

///|
async test "download_package_uri_to_cache raises on sha256 mismatch" {
  let zip = build_fixture_zip()
  let cache_root = @xfs.tmpdir(prefix="pkspec-download-bad-")
  defer (@xfs.rmdir(cache_root, recursive=true) catch { _ => () })
  @async.with_task_group(group => {
    let server = @async_http.Server(@socket.Addr::parse("127.0.0.1:0"))
    let port = server.addr.port()
    let metadata = "{\"packageZipUrl\":\"http://127.0.0.1:\{port}/p.zip\",\"packageZipChecksums\":{\"sha256\":\"deadbeef\"}}"
    group.spawn_bg(() => {
      defer server.close()
      {
        let (conn, _) = server.accept()
        defer conn.close()
        ignore(conn.read_request())
        conn.skip_request_body()
        conn.send_response(200, "OK")
        conn.write_string(metadata)
        conn.end_response()
      }
      let (conn, _) = server.accept()
      defer conn.close()
      ignore(conn.read_request())
      conn.skip_request_body()
      conn.send_response(200, "OK")
      conn.write(zip)
      conn.end_response()
    })
    let uri = "package://127.0.0.1:\{port}/p/n@1.0.0"
    let raised = try {
      download_package_uri_to_cache(uri, cache_root~)
      false
    } catch {
      LoaderError(message) => message.contains("sha256 mismatch")
    }
    assert_eq(raised, true)
  })
}
