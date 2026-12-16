(* A connection, to a server of the test's own. *)

module Line = Stream.Line

let about =
  {
    Guitype.App.name = "Telly";
    version = "0";
    description = "";
    maker = "";
    since = 2026;
  }

let now () = Ptime.epoch

let rec head request =
  match Eio.Buf_read.line request with
  | "" -> []
  | line -> String.lowercase_ascii line :: head request

let with_server answer f =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let net = Eio.Stdenv.net env in
  let socket =
    Eio.Net.listen ~sw ~backlog:4 net (`Tcp (Eio.Net.Ipaddr.V4.loopback, 0))
  in
  Eio.Fiber.fork_daemon ~sw (fun () ->
      while true do
        Eio.Net.accept_fork ~sw socket ~on_error:ignore (fun client _address ->
            answer client (head (Eio.Buf_read.of_flow ~max_size:8192 client)))
      done;
      `Stop_daemon);
  let web =
    Guitype_web.create ~sw ~net ~mono_clock:(Eio.Stdenv.mono_clock env) ~about
  in
  match Eio.Net.listening_addr socket with
  | `Tcp (_, port) -> f web (Printf.sprintf "http://127.0.0.1:%d/" port)
  | `Unix _ -> Alcotest.fail "no port"

let say client text = Eio.Flow.copy_string text client

let whole client body =
  say client
    (Printf.sprintf
       "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s"
       (String.length body) body)

let list = "#EXTM3U\n#EXTINF:4,\na.ts\n"

let playlist () =
  with_server (fun client head ->
      match head with
      | "get / http/1.1" :: _ ->
          say client
            "HTTP/1.1 302 Found\r\n\
             Set-Cookie: seen=1\r\n\
             Location: /list.m3u8\r\n\
             Connection: close\r\n\
             Content-Length: 0\r\n\
             \r\n"
      | head ->
          Alcotest.(check bool)
            "its cookie, its agent and where it is from" true
            (List.for_all
               (fun line -> List.mem line head)
               [
                 "cookie: seen=1";
                 "user-agent: a box";
                 "referer: http://from.example/";
               ]);
          whole client list)
  @@ fun web url ->
  let line =
    Line.create web ~now ~user_agent:"A box" ~referrer:"http://from.example/" ()
  in
  match Line.look line url with
  | Ok (Playlist { body; address }) ->
      Alcotest.(check string) "read" list body;
      Alcotest.(check string) "where it was" (url ^ "list.m3u8") address
  | Ok (Endless _) -> Alcotest.fail "taken for a broadcast"
  | Error e -> Alcotest.fail (Line.error_to_string e)

let broadcast () =
  with_server (fun client _ ->
      say client "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n";
      while true do
        say client (String.make 188 'G');
        Eio.Fiber.yield ()
      done)
  @@ fun web url ->
  match Line.look (Line.create web ~now ()) url with
  | Ok (Endless address) -> Alcotest.(check string) "left there" url address
  | Ok (Playlist _) -> Alcotest.fail "taken for a playlist"
  | Error e -> Alcotest.fail (Line.error_to_string e)

let refused () =
  with_server (fun client _ ->
      say client
        "HTTP/1.1 403 Forbidden\r\n\
         Connection: close\r\n\
         Content-Length: 0\r\n\
         \r\n")
  @@ fun web url ->
  match Line.get (Line.create web ~now ()) url with
  | Ok _ -> Alcotest.fail "shown"
  | Error e ->
      Alcotest.(check string)
        "why"
        "Its server does not show it to you, perhaps for the country you are \
         in."
        (Line.error_to_string e)

let () =
  let case name f = Alcotest.test_case name `Quick f in
  Alcotest.run "line"
    [
      ( "line",
        [
          case "a playlist" playlist;
          case "a broadcast without end" broadcast;
          case "refused" refused;
        ] );
    ]
